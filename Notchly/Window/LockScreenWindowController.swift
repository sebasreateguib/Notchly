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
/// El próximo bloqueo empieza como lo dejaste con el clic (ver `lockScreenStartsMini`) y sin la letra.
/// Entre los dos modos hay una animación: la ventana grande lleva la carátula hasta la miniatura (o de
/// vuelta) y al final se intercambia con la del mini, que es igual en ese punto.
///
/// Las teclas y clics se leen con `CGEventSource` (cuánto pasó desde la última tecla o clic),
/// que no pide permisos de accesibilidad.
@MainActor
final class LockScreenWindowController {
    private let music: MusicService
    private let lockMonitor = ScreenLockMonitor()
    private let volume = SystemVolumeService()
    private let brightness = BrightnessService()
    /// La píldora de volumen y brillo al borde izquierdo (LockScreenLevelPill), en su propia ventana
    /// chica: el mini y la carátula grande no cubren ese borde en los dos modos.
    private let levelModel = LockScreenLevelModel()
    private var levelPanel: LockScreenPanel?
    private var levelHideGeneration = 0
    private let onVisibilityChanged: (Bool) -> Void

    /// Tocaron el botón de Face ID de la carátula a pantalla completa.
    var onFaceID: (() -> Void)?
    /// Face ID está listo para escanear (lo dice FaceIDController): la carátula muestra su botón.
    var isFaceIDReady = false {
        didSet { if isFaceIDReady != oldValue { updateRootView() } }
    }
    /// La carátula a pantalla completa está a la vista, o entrando o saliendo.
    var isArtworkExpanded: Bool { isVisible || mode == .expanded }

    private var lockSpace: NotchSpace?
    private var panel: LockScreenPanel?
    private var isVisible = false
    /// Mini reproductor (carátula reducida).
    private var miniPanel: LockScreenPanel?
    private var isMiniVisible = false
    private var miniFadeGeneration = 0
    /// Animación entre la carátula a pantalla completa y el mini.
    private enum Morph { case none, collapsing, expanding }
    private var morph = Morph.none
    /// Sube con cada animación nueva o cancelada; así los pasos de una vieja no tocan la actual.
    private var morphGeneration = 0
    private let transition = LockScreenTransition()
    private var mode = Mode.hidden
    /// Para expandir. Arranca despacio y frena largo: moviendo algo tan grande, un resorte se siente como
    /// un golpe.
    private static let expandAnimation = Animation.timingCurve(0.42, 0, 0.16, 1, duration: 0.8)
    private static let expandDuration = Duration.milliseconds(800)
    /// Para reducir: más rápida y sale casi de inmediato, porque ya quieres llegar al login.
    private static let collapseAnimation = Animation.timingCurve(0.3, 0, 0.15, 1, duration: 0.45)
    private static let collapseDuration = Duration.milliseconds(450)
    /// El cruce entre la ventana grande y el mini, cuando se ven iguales.
    private static let handoffDuration: TimeInterval = 0.22
    /// El overlay está reducido al mini en este bloqueo.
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
        prepareLevelWindow()
        volume.onChange = { [weak self] value, muted in
            self?.showLevel(.volume, value: value, isMuted: muted)
        }
        brightness.onChange = { [weak self] value in
            self?.showLevel(.brightness, value: value, isMuted: false)
        }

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
        cancelMorph()
        mode = .hidden
        observationTask?.cancel()
        observationTask = nil
        resumePendingContinuation()
        removePreviewEscMonitor()
        stopInputWatch()
        stopCollapsedWatch()

        lockMonitor.stop()
        stopLevelServices()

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
                // Si la pantalla se duerme estando bloqueada, al despertar vuelve a salir como la
                // dejaste, aunque una tecla la haya reducido.
                let isAsleep = self.lockMonitor.isScreenAsleep
                if isAsleep != wasAsleep {
                    wasAsleep = isAsleep
                    if isAsleep, isLocked { self.isDismissedForCurrentLock = NotchSettings.lockScreenStartsMini }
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
        isDismissedForCurrentLock = NotchSettings.lockScreenStartsMini
        activeDuringCurrentLock = false
        // La letra no queda puesta para la próxima vez. Al final: guardar avisa a `defaultsObserver`.
        UserDefaults.standard.set(false, forKey: NotchSettings.lockScreenLyricsShownKey)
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

        self.mode = mode
        // Solo se anima si se ve: bloqueada, con la pantalla despierta y sin "Reducir movimiento".
        let animates = lockMonitor.isLocked && !lockMonitor.isScreenAsleep
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        switch mode {
        case .expanded:
            if animates, morph == .expanding {
                updateRootView()
            } else if animates, isMiniVisible || morph == .collapsing {
                expandAnimated()
            } else {
                if morph != .none { panel?.alphaValue = 1 }
                cancelMorph()
                transition.progress = 0
                hideMini()
                showPanel()
            }
        case .mini:
            if animates, isVisible {
                collapseAnimated()
            } else {
                cancelMorph()
                hidePanel()
                showMini()
            }
        case .hidden:
            cancelMorph()
            hidePanel()
            hideMini()
        }
        // Oculta, la vista igual tiene que saber si montar o soltar el video.
        if !isVisible { updateRootView() }
    }

    // MARK: - Animación entre pantalla completa y mini

    private func cancelMorph() {
        morph = .none
        morphGeneration += 1
    }

    /// La ventana grande se encoge hasta el mini; al llegar, el mini aparece encima y ella se va.
    private func collapseAnimated() {
        guard morph != .collapsing else { return }
        morph = .collapsing
        morphGeneration += 1
        let generation = morphGeneration
        removePreviewEscMonitor()
        stopInputWatch()
        withAnimation(Self.collapseAnimation) {
            transition.progress = 1
        }
        Task { [weak self] in
            try? await Task.sleep(for: Self.collapseDuration)
            guard let self, self.morphGeneration == generation else { return }
            self.showMini(duration: Self.handoffDuration) { [weak self] in
                guard let self, self.morphGeneration == generation else { return }
                self.morph = .none
                self.hidePanel()
            }
        }
    }

    /// La ventana grande entra debajo del mini con su mismo aspecto, el mini se va y ella crece.
    /// Si todavía se estaba reduciendo, da la vuelta desde donde iba.
    private func expandAnimated() {
        guard let screen = Self.preferredScreen(), let panel else { return }
        morph = .expanding
        morphGeneration += 1
        let generation = morphGeneration
        // Las teclas y clics de antes (el clic que expande) no cuentan.
        shownAt = ProcessInfo.processInfo.systemUptime
        startInputWatch()

        let wasVisible = isVisible
        if !wasVisible {
            transition.progress = 1
            isVisible = true
            fadeGeneration += 1
            startLevelServices()
            updateRootView()
            panel.setFrame(screen.frame, display: true)
            panel.contentView?.frame = NSRect(origin: .zero, size: screen.frame.size)
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            lockSpace?.moveExclusively(panel)
            miniPanel?.orderFrontRegardless()
            onVisibilityChanged(true)
        }

        Task { [weak self] in
            // Un par de cuadros para que la vista se dibuje reducida antes de mostrarla.
            if !wasVisible { try? await Task.sleep(for: .milliseconds(40)) }
            guard let self, self.morphGeneration == generation else { return }
            panel.alphaValue = 1
            self.hideMini(duration: Self.handoffDuration)
            self.updateRootView()
            withAnimation(Self.expandAnimation) {
                self.transition.progress = 0
            }
            try? await Task.sleep(for: Self.expandDuration)
            guard self.morphGeneration == generation else { return }
            self.morph = .none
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
            topSafeArea: screen.safeAreaInsets.top,
            // Oculta, la vista no necesita actualizar el reloj ni el progreso.
            isScreenAsleep: lockMonitor.isScreenAsleep || !isVisible,
            mountsVideo: !lockMonitor.isScreenAsleep && (isVisible || mode == .mini),
            miniBottom: Self.miniBottom(),
            transition: transition,
            isPreview: isPreviewing,
            showsFaceID: isFaceIDReady,
            onFaceID: { [weak self] in self?.onFaceID?() },
            onDismiss: { [weak self] in self?.dismissFromUser(remember: true) }
        )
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
        startLevelServices()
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
        if !isMiniVisible { stopLevelServices() }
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
        // Encima de la ventana grande: al animar, se cruzan una sobre la otra.
        panel.level = NSWindow.Level(rawValue: panel.level.rawValue + 1)
        let hosting = NSHostingView(rootView: LockScreenMiniPlayerView(music: music) { [weak self] in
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
        let bottom = screen.frame.minY + miniBottom()
        return NSRect(x: screen.frame.midX - size.width / 2 - margin,
                      y: bottom - margin,
                      width: size.width + 2 * margin,
                      height: size.height + 2 * margin)
    }

    /// Altura del cristal del mini sobre el borde de abajo.
    private static func miniBottom() -> CGFloat {
        let gap: CGFloat = 20
        return lowestFreeHeight() + gap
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

    private func showMini(duration: TimeInterval = 0.25, completion: (@MainActor () -> Void)? = nil) {
        guard let screen = Self.preferredScreen() else { return }
        if miniPanel == nil { prepareMiniWindow() }
        guard let miniPanel else { return }
        startCollapsedWatch()
        guard !isMiniVisible else {
            completion?()
            return
        }
        isMiniVisible = true
        miniFadeGeneration += 1
        startLevelServices()  // para la píldora de volumen y brillo

        miniPanel.setFrame(Self.miniFrame(on: screen), display: true)
        miniPanel.alphaValue = 0
        miniPanel.orderFrontRegardless()
        lockSpace?.moveExclusively(miniPanel)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            miniPanel.animator().alphaValue = 1
        } completionHandler: {
            MainActor.assumeIsolated { completion?() }
        }
    }

    private func hideMini(animated: Bool = true, duration: TimeInterval = 0.18) {
        stopCollapsedWatch()
        guard isMiniVisible, let miniPanel else { return }
        isMiniVisible = false
        miniFadeGeneration += 1
        if !isVisible { stopLevelServices() }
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
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            miniPanel.animator().alphaValue = 0
        } completionHandler: {
            MainActor.assumeIsolated { finish() }
        }
    }

    private func expandFromMini() {
        isDismissedForCurrentLock = false
        NotchSettings.lockScreenStartsMini = false
        evaluateVisibility()
    }

    // MARK: - Píldora de volumen y brillo

    /// Mientras el overlay o el mini están a la vista, se escuchan el volumen y el brillo.
    private func startLevelServices() {
        volume.start()
        brightness.start()
    }

    private func stopLevelServices() {
        volume.stop()
        brightness.stop()
        hideLevel(animated: false)
    }

    private func prepareLevelWindow() {
        guard let screen = Self.preferredScreen() else { return }
        let panel = LockScreenPanel(contentRect: Self.levelFrame(on: screen))
        // Encima del mini y de la ventana grande.
        panel.level = NSWindow.Level(rawValue: panel.level.rawValue + 2)
        let hosting = NSHostingView(rootView: LockScreenLevelPill(
            model: levelModel,
            onSet: { [weak self] value in self?.setLevel(value) },
            onTouch: { [weak self] in self?.scheduleLevelHide() }
        ))
        hosting.frame = NSRect(origin: .zero, size: panel.frame.size)
        panel.contentView = hosting
        levelPanel = panel
    }

    /// Pegada al borde izquierdo y al centro de la pantalla, como en el iPhone. La ventana se sale
    /// un poco por la izquierda (`overhang`): ahí nace la protuberancia del borde.
    private static func levelFrame(on screen: NSScreen) -> NSRect {
        let size = LockScreenLevelPill.panelSize
        return NSRect(x: screen.frame.minX - LockScreenLevelPill.overhang,
                      y: screen.frame.midY - size.height / 2,
                      width: size.width, height: size.height)
    }

    private func showLevel(_ kind: LockScreenLevelModel.Kind, value: Float, isMuted: Bool) {
        guard isVisible || isMiniVisible, let screen = Self.preferredScreen() else { return }
        // Mientras la arrastras, el valor es el del dedo: lo que llega de macOS va un poco atrasado.
        guard !levelModel.isDragging else { return }
        if levelPanel == nil { prepareLevelWindow() }
        guard let levelPanel else { return }

        levelModel.kind = kind
        levelModel.value = value
        levelModel.isMuted = isMuted
        levelModel.isExpanded = true
        levelHideGeneration += 1
        if !levelPanel.isVisible {
            levelPanel.setFrame(Self.levelFrame(on: screen), display: true)
            levelPanel.alphaValue = 1
            levelPanel.orderFrontRegardless()
            lockSpace?.moveExclusively(levelPanel)
        }
        levelModel.isShown = true
        scheduleLevelHide()
    }

    /// Lo arrastraste: cambia lo que se está mostrando.
    private func setLevel(_ value: Float) {
        switch levelModel.kind {
        case .volume:
            guard volume.canSetVolume else { return }
            if volume.isMuted, value > 0, volume.canMute { volume.setMuted(false) }
            volume.setVolume(value)
            levelModel.isMuted = false
        case .brightness:
            brightness.set(value)
        }
    }

    /// Dos tiempos, como en iOS: ~0.9 s después del último cambio la píldora se adelgaza, y ~1.4 s
    /// después se va. Si la estás tocando, espera.
    private func scheduleLevelHide() {
        levelHideGeneration += 1
        let generation = levelHideGeneration
        levelModel.isExpanded = true
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(900))
            while let self, self.levelHideGeneration == generation, self.levelModel.isInteracting {
                try? await Task.sleep(for: .milliseconds(300))
            }
            guard let self, self.levelHideGeneration == generation else { return }
            self.levelModel.isExpanded = false
            try? await Task.sleep(for: .milliseconds(1400))
            while self.levelHideGeneration == generation, self.levelModel.isInteracting {
                try? await Task.sleep(for: .milliseconds(300))
                if self.levelModel.isInteracting, self.levelHideGeneration == generation {
                    self.levelModel.isExpanded = true
                }
            }
            guard self.levelHideGeneration == generation else { return }
            self.hideLevel(animated: true)
        }
    }

    private func hideLevel(animated: Bool) {
        levelHideGeneration += 1
        let generation = levelHideGeneration
        levelModel.isShown = false
        levelModel.isExpanded = false
        levelModel.isDragging = false
        levelModel.isHovering = false
        guard let levelPanel, levelPanel.isVisible else { return }
        let finish: @MainActor () -> Void = { [weak self] in
            guard let self, self.levelHideGeneration == generation, !self.levelModel.isShown else { return }
            self.lockSpace?.remove(levelPanel)
            levelPanel.orderOut(nil)
        }
        guard animated else {
            finish()
            return
        }
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            finish()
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
                if let request = self.loginRequest() {
                    self.dismissFromUser(remember: request == .click)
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
            // Un clic en la píldora de volumen también le llegó al overlay.
            let reached = max(panel.lastMouseDownUptime, levelPanel?.lastMouseDownUptime ?? 0)
            if reached < clickTime - 0.25 { return .click }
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

    /// Face ID empezó a escanear: la carátula a pantalla completa se reduce al mini para que se vea
    /// el notch, igual que con una tecla.
    func shrinkForFaceID() {
        guard lockMonitor.isLocked, !isDismissedForCurrentLock else { return }
        dismissFromUser(remember: false)
    }

    /// `remember`: lo redujiste con un clic, así que el próximo bloqueo también empieza reducido.
    private func dismissFromUser(remember: Bool) {
        if isPreviewing {
            isPreviewing = false
        } else {
            isDismissedForCurrentLock = true
            if remember { NotchSettings.lockScreenStartsMini = true }
        }
        evaluateVisibility()
    }

    private func installPreviewEscMonitor() {
        guard previewEscMonitor == nil else { return }
        previewEscMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 { // Esc
                MainActor.assumeIsolated { self?.dismissFromUser(remember: false) }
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
        if levelModel.isShown, let levelPanel, let screen = Self.preferredScreen() {
            levelPanel.setFrame(Self.levelFrame(on: screen), display: true)
        }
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
