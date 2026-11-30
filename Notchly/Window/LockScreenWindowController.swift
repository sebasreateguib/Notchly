import AppKit
import SwiftUI

/// Muestra el reproductor de música a pantalla completa sobre la pantalla bloqueada
/// usando un `NotchSpace` a nivel 400 (`kSLSSpaceAbsoluteLevelNotificationCenterAtScreenLock`).
///
/// El overlay tapa el campo de contraseña de macOS, así que nunca puede dejarte encerrado:
/// - Cualquier tecla lo quita al instante. La tecla igual llega al login (el panel nunca toma
///   el teclado), así que puedes escribir la contraseña directo.
/// - Un clic fuera de los controles también lo quita, y lo mismo si el clic no llega al panel.
/// - Touch ID funciona siempre, con o sin overlay.
///
/// Al quitarlo no desaparece del todo: se reduce a un mini reproductor abajo al centro (como el
/// widget de "Ahora suena" de macOS en el video de referencia). Clic en su carátula: vuelve a
/// pantalla completa. Está debajo del reloj, así que no tapa el login y se queda mientras escribes.
/// Las teclas y clics se leen con `CGEventSource` (cuánto pasó desde la última tecla o clic),
/// que no pide permisos de accesibilidad.
@MainActor
final class LockScreenWindowController {
    private let music: MusicService
    private let lockMonitor = ScreenLockMonitor()
    private let volume = SystemVolumeService()
    private let onVisibilityChanged: (Bool) -> Void

    private var lockSpace: NotchSpace?
    private var panel: LockScreenPanel?
    private var isVisible = false
    /// Mini reproductor (carátula reducida).
    private var miniPanel: LockScreenPanel?
    private var isMiniVisible = false
    private var miniFadeGeneration = 0
    /// Si el usuario ocultó el overlay manualmente en esta sesión de bloqueo (para ver el login).
    private var isDismissedForCurrentLock = false
    /// Recuerda si el overlay ya se activó en este bloqueo, para que pausar no lo cierre de golpe.
    private var activeDuringCurrentLock = false
    /// Modo de vista previa (desde la barra de menú, sin bloquear la Mac).
    private var isPreviewing = false

    private var observationTask: Task<Void, Never>?
    private var pendingContinuation: CheckedContinuation<Void, Never>?
    private var previewEscMonitor: Any?
    private var screenObserver: NSObjectProtocol?
    private var defaultsObserver: NSObjectProtocol?
    private var previewObserver: NSObjectProtocol?
    private var inputWatchTask: Task<Void, Never>?
    /// Con el mini a la vista: clics que no le llegan (expandir).
    private var collapsedWatchTask: Task<Void, Never>?
    /// Cuándo se mostró el overlay (`systemUptime`). Las teclas o clics de antes no cuentan
    /// (por ejemplo, el Ctrl-Cmd-Q con el que bloqueaste).
    private var shownAt: TimeInterval = 0
    /// Sube cada vez que se muestra o se oculta; así un fundido viejo no oculta un overlay nuevo.
    private var fadeGeneration = 0

    static let previewNotification = Notification.Name("com.notchly.previewLockScreen")

    init(music: MusicService, onVisibilityChanged: @escaping (Bool) -> Void) {
        self.music = music
        self.onVisibilityChanged = onVisibilityChanged
    }

    func start() {
        lockMonitor.start()
        prepareWindow()
        prepareMiniWindow()

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.reposition() }
        }

        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.evaluateVisibility() }
        }

        previewObserver = NotificationCenter.default.addObserver(
            forName: Self.previewNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.togglePreview() }
        }

        startObservingState()
        evaluateVisibility()
    }

    func tearDown() {
        observationTask?.cancel()
        observationTask = nil
        resumePendingContinuation()
        removePreviewEscMonitor()
        stopInputWatch()
        stopCollapsedWatch()

        lockMonitor.stop()
        volume.stop()

        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        if let defaultsObserver { NotificationCenter.default.removeObserver(defaultsObserver) }
        if let previewObserver { NotificationCenter.default.removeObserver(previewObserver) }
        screenObserver = nil
        defaultsObserver = nil
        previewObserver = nil

        hidePanel(animated: false)
        hideMini(animated: false)
        lockSpace?.destroy()
        lockSpace = nil
    }

    func togglePreview() {
        if isPreviewing {
            isPreviewing = false
        } else {
            guard music.nowPlaying != nil else { return }
            isPreviewing = true
        }
        evaluateVisibility()
    }

    // MARK: - Observación

    private func startObservingState() {
        observationTask?.cancel()
        observationTask = Task { [weak self] in
            var wasLocked = false
            var wasAsleep = false
            while !Task.isCancelled {
                guard let self else { return }
                await withCheckedContinuation { continuation in
                    self.pendingContinuation = continuation
                    withObservationTracking {
                        _ = self.lockMonitor.isLocked
                        _ = self.lockMonitor.isScreenAsleep
                        _ = self.music.nowPlaying?.isPlaying
                        _ = self.music.nowPlaying?.trackID
                        _ = self.music.showsLiveActivity
                    } onChange: { [weak self] in
                        Task { @MainActor in
                            self?.resumePendingContinuation()
                        }
                    }
                }
                guard !Task.isCancelled else { return }
                let isLocked = self.lockMonitor.isLocked
                if isLocked != wasLocked {
                    wasLocked = isLocked
                    self.handleLockStateChange(isLocked: isLocked)
                }
                // Si la pantalla se duerme estando bloqueada, al despertar vuelve a salir la carátula
                // aunque la hayas quitado antes.
                let isAsleep = self.lockMonitor.isScreenAsleep
                if isAsleep != wasAsleep {
                    wasAsleep = isAsleep
                    if isAsleep, isLocked { self.isDismissedForCurrentLock = false }
                    // La tecla o el clic con que despertaste la pantalla no quita la carátula;
                    // la siguiente tecla (la primera de la contraseña) sí.
                    if !isAsleep { self.shownAt = ProcessInfo.processInfo.systemUptime }
                }
                self.evaluateVisibility()
            }
        }
    }

    private func resumePendingContinuation() {
        guard let continuation = pendingContinuation else { return }
        pendingContinuation = nil
        continuation.resume()
    }

    private func handleLockStateChange(isLocked: Bool) {
        if isLocked { isPreviewing = false }
        isDismissedForCurrentLock = false
        activeDuringCurrentLock = false
    }

    private var isEnabled: Bool {
        if UserDefaults.standard.object(forKey: NotchSettings.lockScreenPlayerKey) == nil {
            return NotchSettings.lockScreenPlayerDefault
        }
        return UserDefaults.standard.bool(forKey: NotchSettings.lockScreenPlayerKey)
    }

    private enum Mode { case hidden, expanded, mini }

    private func evaluateVisibility() {
        let mode: Mode

        if isPreviewing {
            mode = music.nowPlaying != nil ? .expanded : .hidden
        } else if lockMonitor.isLocked, isEnabled {
            let hasPlayingOrGrace = (music.nowPlaying?.isPlaying == true) || music.showsLiveActivity
            if hasPlayingOrGrace {
                activeDuringCurrentLock = true
            }
            if music.nowPlaying == nil {
                activeDuringCurrentLock = false
            }
            if !activeDuringCurrentLock || music.nowPlaying == nil {
                mode = .hidden
            } else if !isDismissedForCurrentLock {
                mode = .expanded
            } else {
                mode = .mini
            }
        } else {
            mode = .hidden
        }

        // Al reducir o expandir, una ventana se desvanece mientras la otra aparece (~0.2 s, como en
        // el video de referencia).
        switch mode {
        case .expanded:
            hideMini()
            showPanel()
        case .mini:
            hidePanel()
            showMini()
        case .hidden:
            hidePanel()
            hideMini()
        }
    }

    // MARK: - Ventana

    /// Crea la ventana, la vista y el Space de bloqueo de entrada, para que al bloquear
    /// solo haya que mostrarla (antes se creaba todo justo al bloquear y tardaba).
    private func prepareWindow() {
        guard let screen = Self.preferredScreen() else { return }
        let panel = LockScreenPanel(contentRect: screen.frame)
        panel.alphaValue = 0
        let hosting = NSHostingView(rootView: makeRootView(screen: screen))
        hosting.frame = NSRect(origin: .zero, size: screen.frame.size)
        panel.contentView = hosting
        self.panel = panel
        lockSpace = NotchSpace(level: NotchSpace.lockScreenLevel)
    }

    private func makeRootView(screen: NSScreen) -> LockScreenMusicView {
        LockScreenMusicView(
            music: music,
            volume: volume,
            topSafeArea: screen.safeAreaInsets.top,
            // Oculta, la vista no necesita actualizar el reloj ni el progreso.
            isScreenAsleep: lockMonitor.isScreenAsleep || !isVisible,
            isPreview: isPreviewing
        ) { [weak self] in
            self?.dismissFromUser()
        }
    }

    private func updateRootView() {
        guard let panel, let screen = Self.preferredScreen(),
              let hosting = panel.contentView as? NSHostingView<LockScreenMusicView> else { return }
        hosting.rootView = makeRootView(screen: screen)
    }

    private func showPanel() {
        guard let screen = Self.preferredScreen() else { return }
        if panel == nil { prepareWindow() }
        guard let panel else { return }

        if lockMonitor.isLocked {
            removePreviewEscMonitor()
            startInputWatch()
        } else {
            installPreviewEscMonitor()
            stopInputWatch()
        }

        guard !isVisible else {
            updateRootView()
            return
        }
        isVisible = true
        shownAt = ProcessInfo.processInfo.systemUptime
        fadeGeneration += 1
        volume.start()
        updateRootView()

        if panel.frame != screen.frame {
            panel.setFrame(screen.frame, display: true)
            panel.contentView?.frame = NSRect(origin: .zero, size: screen.frame.size)
        }
        // Entra transparente y en el mismo momento se muda al Space de bloqueo, saliendo del
        // escritorio del usuario. Si quedara en el escritorio, se vería achicada dentro de la
        // animación de bloqueo de macOS antes de aparecer a pantalla completa.
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        lockSpace?.moveExclusively(panel)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.25
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
        }
        onVisibilityChanged(true)
    }

    /// Se desvanece y se quita de la pantalla; la ventana y la vista quedan listas para la próxima vez.
    private func hidePanel(animated: Bool = true) {
        removePreviewEscMonitor()
        stopInputWatch()
        guard isVisible, let panel else { return }
        isVisible = false
        fadeGeneration += 1
        let generation = fadeGeneration
        volume.stop()
        onVisibilityChanged(false)

        let finish: @MainActor () -> Void = { [weak self] in
            guard let self, self.fadeGeneration == generation else { return }
            self.lockSpace?.remove(panel)
            panel.orderOut(nil)
            self.updateRootView()  // detiene el reloj y el progreso mientras está oculta
        }
        guard animated else {
            panel.alphaValue = 0
            finish()
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0
        } completionHandler: {
            MainActor.assumeIsolated { finish() }
        }
    }

    // MARK: - Mini reproductor

    private func prepareMiniWindow() {
        guard let screen = Self.preferredScreen() else { return }
        let panel = LockScreenPanel(contentRect: Self.miniFrame(on: screen))
        panel.alphaValue = 0
        let hosting = NSHostingView(rootView: LockScreenMiniPlayerView(music: music, volume: volume) { [weak self] in
            self?.expandFromMini()
        })
        hosting.frame = NSRect(origin: .zero, size: panel.frame.size)
        panel.contentView = hosting
        miniPanel = panel
    }

    /// Justo encima de lo primero que dibuja macOS abajo, para no taparlo:
    /// 1. el mensaje de bloqueo, si hay uno;
    /// 2. si no, el avatar con tu nombre;
    /// 3. si el avatar está oculto, el texto "Touch ID or Enter Password".
    ///
    /// Notchly no ve lo que dibuja macOS (la pantalla bloqueada es una sola imagen de `loginwindow`),
    /// pero sí lee su configuración en las preferencias de loginwindow: `LoginwindowText` (el
    /// mensaje) y `HideUserAvatarAndName`. Las alturas están medidas en una captura de la pantalla
    /// bloqueada (14", 1512 × 982 pt), desde el borde de abajo.
    private static func miniFrame(on screen: NSScreen) -> NSRect {
        let margin = LockScreenMiniPlayerView.margin
        let size = LockScreenMiniPlayerView.size
        let gap: CGFloat = 20
        let bottom = screen.frame.minY + lowestFreeHeight() + gap
        return NSRect(x: screen.frame.midX - size.width / 2 - margin,
                      y: bottom - margin,
                      width: size.width + 2 * margin,
                      height: size.height + 2 * margin)
    }

    /// Hasta qué altura (desde el borde de abajo) llega lo que dibuja macOS en la pantalla bloqueada.
    private static func lowestFreeHeight() -> CGFloat {
        let loginwindow = UserDefaults(suiteName: "/Library/Preferences/com.apple.loginwindow")
        let message = loginwindow?.string(forKey: "LoginwindowText") ?? ""
        if !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return 225  // arriba del mensaje
        }
        if loginwindow?.bool(forKey: "HideUserAvatarAndName") != true {
            return 168  // arriba del avatar
        }
        return 72  // arriba de "Touch ID or Enter Password"
    }

    private func showMini() {
        guard let screen = Self.preferredScreen() else { return }
        if miniPanel == nil { prepareMiniWindow() }
        guard let miniPanel else { return }
        startCollapsedWatch()
        guard !isMiniVisible else { return }
        isMiniVisible = true
        miniFadeGeneration += 1
        volume.start()  // para la barra de volumen del mini

        miniPanel.setFrame(Self.miniFrame(on: screen), display: true)
        miniPanel.alphaValue = 0
        miniPanel.orderFrontRegardless()
        lockSpace?.moveExclusively(miniPanel)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.25
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            miniPanel.animator().alphaValue = 1
        }
    }

    private func hideMini(animated: Bool = true) {
        stopCollapsedWatch()
        guard isMiniVisible, let miniPanel else { return }
        isMiniVisible = false
        miniFadeGeneration += 1
        volume.stop()
        let generation = miniFadeGeneration

        let finish: @MainActor () -> Void = { [weak self] in
            guard let self, self.miniFadeGeneration == generation else { return }
            self.lockSpace?.remove(miniPanel)
            miniPanel.orderOut(nil)
        }
        guard animated else {
            miniPanel.alphaValue = 0
            finish()
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            miniPanel.animator().alphaValue = 0
        } completionHandler: {
            MainActor.assumeIsolated { finish() }
        }
    }

    private func expandFromMini() {
        isDismissedForCurrentLock = false
        evaluateVisibility()
    }

    // MARK: - Salida de emergencia: teclas y clics

    /// Mientras el overlay está sobre la pantalla bloqueada, revisa 10 veces por segundo si
    /// apretaste una tecla o hiciste un clic que no llegó a los controles.
    private func startInputWatch() {
        guard inputWatchTask == nil else { return }
        inputWatchTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, !Task.isCancelled else { return }
                if self.loginRequest() != nil {
                    self.dismissFromUser()
                    return
                }
            }
        }
    }

    private func stopInputWatch() {
        inputWatchTask?.cancel()
        inputWatchTask = nil
    }

    private enum LoginRequest { case key, click }

    private func loginRequest() -> LoginRequest? {
        // Con la pantalla dormida no se ve nada: la tecla que la despierta no cuenta.
        guard !lockMonitor.isScreenAsleep else { return nil }
        let now = ProcessInfo.processInfo.systemUptime
        let visibleFor = now - shownAt

        // Cualquier tecla (las de volumen y multimedia no cuentan: no son keyDown).
        let sinceKey = CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .keyDown)
        if sinceKey < visibleFor { return .key }

        // Un clic que el panel no recibió (cayó al login de macOS): el overlay no te deja
        // interactuar, así que mejor quitarlo.
        let sinceClick = min(
            CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .leftMouseDown),
            CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .rightMouseDown)
        )
        if sinceClick < visibleFor, let panel {
            let clickTime = now - sinceClick
            if panel.lastMouseDownUptime < clickTime - 0.25 { return .click }
        }
        return nil
    }

    /// Con el mini a la vista y la Mac bloqueada, revisa 10 veces por segundo si hubo un clic sobre
    /// el mini que no le llegó (por si la pantalla bloqueada no le pasa los clics): lo toma como
    /// clic en la carátula y expande.
    private func startCollapsedWatch() {
        guard collapsedWatchTask == nil, lockMonitor.isLocked else { return }
        let collapsedAt = ProcessInfo.processInfo.systemUptime
        collapsedWatchTask = Task { [weak self] in
            var lastClick = collapsedAt
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, !Task.isCancelled else { return }
                guard !self.lockMonitor.isScreenAsleep else { continue }
                let now = ProcessInfo.processInfo.systemUptime
                let sinceClick = CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .leftMouseDown)
                let clickTime = now - sinceClick
                guard clickTime > lastClick + 0.05 else { continue }
                lastClick = clickTime
                guard let miniPanel = self.miniPanel,
                      miniPanel.frame.insetBy(dx: LockScreenMiniPlayerView.margin,
                                              dy: LockScreenMiniPlayerView.margin)
                          .contains(NSEvent.mouseLocation),
                      miniPanel.lastMouseDownUptime < clickTime - 0.25
                else { continue }
                self.collapsedWatchTask = nil
                self.expandFromMini()
                return
            }
        }
    }

    private func stopCollapsedWatch() {
        collapsedWatchTask?.cancel()
        collapsedWatchTask = nil
    }

    private func dismissFromUser() {
        if isPreviewing {
            isPreviewing = false
        } else {
            isDismissedForCurrentLock = true
        }
        evaluateVisibility()
    }

    private func installPreviewEscMonitor() {
        guard previewEscMonitor == nil else { return }
        previewEscMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 { // Esc
                MainActor.assumeIsolated { self?.dismissFromUser() }
                return nil
            }
            return event
        }
    }

    private func removePreviewEscMonitor() {
        guard let monitor = previewEscMonitor else { return }
        NSEvent.removeMonitor(monitor)
        previewEscMonitor = nil
    }

    private func reposition() {
        if isMiniVisible, let miniPanel, let screen = Self.preferredScreen() {
            miniPanel.setFrame(Self.miniFrame(on: screen), display: true)
        }
        guard isVisible, let panel, let screen = Self.preferredScreen() else { return }
        panel.setFrame(screen.frame, display: true)
        if let hosting = panel.contentView as? NSHostingView<LockScreenMusicView> {
            hosting.frame = NSRect(origin: .zero, size: screen.frame.size)
        }
    }

    /// La pantalla con notch si hay una; si no, la principal.
    private static func preferredScreen() -> NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main
    }
}
