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
    /// Cuándo se mostró el overlay (`systemUptime`). Las teclas o clics de antes no cuentan
    /// (por ejemplo, el Ctrl-Cmd-Q con el que bloqueaste).
    private var shownAt: TimeInterval = 0
    /// Sube cada vez que se muestra o se oculta; así un fundido viejo no oculta un overlay nuevo.
    private var fadeGeneration = 0

    static let previewNotification = Notification.Name("com.notchy.previewLockScreen")

    init(music: MusicService, onVisibilityChanged: @escaping (Bool) -> Void) {
        self.music = music
        self.onVisibilityChanged = onVisibilityChanged
    }

    func start() {
        lockMonitor.start()
        prepareWindow()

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

        lockMonitor.stop()
        volume.stop()

        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        if let defaultsObserver { NotificationCenter.default.removeObserver(defaultsObserver) }
        if let previewObserver { NotificationCenter.default.removeObserver(previewObserver) }
        screenObserver = nil
        defaultsObserver = nil
        previewObserver = nil

        hidePanel(animated: false)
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
        if isLocked {
            isPreviewing = false
            isDismissedForCurrentLock = false
            activeDuringCurrentLock = false
        } else {
            isDismissedForCurrentLock = false
            activeDuringCurrentLock = false
        }
    }

    private var isEnabled: Bool {
        if UserDefaults.standard.object(forKey: NotchSettings.lockScreenPlayerKey) == nil {
            return NotchSettings.lockScreenPlayerDefault
        }
        return UserDefaults.standard.bool(forKey: NotchSettings.lockScreenPlayerKey)
    }

    private func evaluateVisibility() {
        let shouldShow: Bool

        if isPreviewing {
            shouldShow = music.nowPlaying != nil
        } else if lockMonitor.isLocked, isEnabled, !isDismissedForCurrentLock {
            let hasPlayingOrGrace = (music.nowPlaying?.isPlaying == true) || music.showsLiveActivity
            if hasPlayingOrGrace {
                activeDuringCurrentLock = true
            }
            if music.nowPlaying == nil {
                activeDuringCurrentLock = false
            }
            shouldShow = activeDuringCurrentLock && music.nowPlaying != nil
        } else {
            shouldShow = false
        }

        if shouldShow {
            showPanel()
        } else {
            hidePanel()
        }
    }

    // MARK: - Ventana

    /// Crea la ventana, la vista y el Space de bloqueo de entrada, para que al bloquear
    /// la carátula aparezca al instante (antes se creaba todo justo al bloquear y tardaba).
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
            isScreenAsleep: lockMonitor.isScreenAsleep,
            isPreview: isPreviewing
        ) { [weak self] in
            self?.dismissFromUser()
        }
    }

    private func showPanel() {
        guard let screen = Self.preferredScreen() else { return }
        if panel == nil { prepareWindow() }
        guard let panel else { return }

        if let hosting = panel.contentView as? NSHostingView<LockScreenMusicView> {
            hosting.rootView = makeRootView(screen: screen)
        }

        if lockMonitor.isLocked {
            lockSpace?.add(panel)
            removePreviewEscMonitor()
            startInputWatch()
        } else {
            lockSpace?.remove(panel)
            installPreviewEscMonitor()
            stopInputWatch()
        }

        guard !isVisible else { return }
        isVisible = true
        shownAt = ProcessInfo.processInfo.systemUptime
        fadeGeneration += 1
        volume.start()

        panel.setFrame(screen.frame, display: true)
        panel.contentView?.frame = NSRect(origin: .zero, size: screen.frame.size)
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.25
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
        }
        onVisibilityChanged(true)
    }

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

    // MARK: - Salida de emergencia: teclas y clics

    /// Mientras el overlay está sobre la pantalla bloqueada, revisa 10 veces por segundo si
    /// apretaste una tecla o hiciste un clic que no llegó a los controles.
    private func startInputWatch() {
        guard inputWatchTask == nil else { return }
        inputWatchTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, !Task.isCancelled else { return }
                if self.userWantsLogin() {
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

    private func userWantsLogin() -> Bool {
        // Con la pantalla dormida no se ve nada: la tecla que la despierta no cuenta.
        guard !lockMonitor.isScreenAsleep else { return false }
        let now = ProcessInfo.processInfo.systemUptime
        let visibleFor = now - shownAt

        // Cualquier tecla (las de volumen y multimedia no cuentan: no son keyDown).
        let sinceKey = CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .keyDown)
        if sinceKey < visibleFor { return true }

        // Un clic que el panel no recibió (cayó al login de macOS): el overlay no te deja
        // interactuar, así que mejor quitarlo.
        let sinceClick = min(
            CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .leftMouseDown),
            CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .rightMouseDown)
        )
        if sinceClick < visibleFor, let panel {
            let clickTime = now - sinceClick
            if panel.lastMouseDownUptime < clickTime - 0.25 { return true }
        }
        return false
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
