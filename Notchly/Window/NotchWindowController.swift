import AppKit
import SwiftUI

/// Crea el panel, lo coloca centrado arriba de la pantalla y lo reubica si cambian las pantallas.
@MainActor
final class NotchWindowController {
    /// Tamaño fijo de la ventana: el notch abierto más grande + margen para la sombra.
    /// Incluye la franja que sobresale por encima de la pantalla (NotchGeometry.topOverflow).
    static let windowSize = CGSize(width: 640, height: NotchGeometry.maxOpenHeight + NotchGeometry.topOverflow)

    private let model: NotchViewModel
    private var panel: NotchPanel?
    /// Ventana de los efectos de luz (NotchEffectsView): toda la pantalla, debajo del notch, sin clics.
    private var effectsPanel: NotchPanel?
    private var screenObserver: NSObjectProtocol?
    /// El Space privado del notch; el tendedero se fija en el mismo.
    let space = NotchSpace()
    private let swipe = TabSwipeDetector()
    private let fileDrag = FileDragDetector()
    private var clearShelfObserver: NSObjectProtocol?
    private var spaceObserver: NSObjectProtocol?
    /// Mientras Face ID se ve, el notch vive en el Space de la pantalla bloqueada (nivel 400): en el suyo
    /// macOS no lo muestra con la Mac bloqueada.
    private var lockSpace: NotchSpace?
    private var isOnLockScreen = false {
        didSet { model.isOnLockScreen = isOnLockScreen }
    }
    /// El reproductor de la pantalla bloqueada lo tiene oculto (`setHidden`).
    private var isHiddenByOverlay = false
    private var lockScreenReturn: Task<Void, Never>?
    private var normalLevel: NSWindow.Level?
    /// Cambios de volumen y brillo, y el momento de conectar el cargador, para mostrarlos en el notch.
    private let volume = SystemVolumeService()
    private let brightness = BrightnessService()
    private let keyboardLight = KeyboardBacklightService()
    /// Notchly se queda con las teclas de volumen y brillo para que no salga el aviso de macOS.
    /// Se revisa cada tanto: cambian los ajustes y el permiso de Accesibilidad.
    private lazy var mediaKeys = MediaKeyInterceptor { [weak self] press in
        self?.handle(press) ?? false
    }
    private var mediaKeysTimer: Timer?
    private var keyboardLightBeforeOff: Float = 0.5
    private let volumeFeedback = NSSound(
        contentsOfFile: "/System/Library/LoginPlugins/BezelServices.loginPlugin/Contents/Resources/volume.aiff",
        byReference: true)
    private let battery = BatteryService()
    private let usageLimits = UsageLimitMonitor()
    /// Caps Lock activado o desactivado, y texto o imágenes copiados, para avisar en el notch.
    private let capsLock = CapsLockMonitor()
    private let copyMonitor = CopyMonitor()
    /// Pegar y tocar Shift. Como las teclas de volumen, se enciende cuando está el permiso.
    private let keyNotices = KeyNoticeMonitor()
    /// Las descargas, para mostrar su avance sin light mode.
    private let downloads = DownloadService()
    /// Algo graba la pantalla, o estás en el hotspot del iPhone: van en las alas.
    private let screenRecording = ScreenRecordingMonitor()
    private let hotspot = HotspotMonitor()
    /// Los audífonos Bluetooth que se conectan.
    private let headphones = HeadphonesMonitor()
    #if DEBUG
    private var simulationObserver: NSObjectProtocol?
    #endif

    init(music: MusicService, calendar: CalendarService, agents: AgentSessionStore) {
        model = NotchViewModel(music: music, calendar: calendar, shelf: ShelfStore(), agents: agents)
    }

    func tearDown() {
        fileDrag.stop()
        volume.stop()
        brightness.stop()
        keyboardLight.stop()
        mediaKeysTimer?.invalidate()
        mediaKeys.stop()
        battery.stop()
        screenRecording.stop()
        hotspot.stop()
        headphones.stop()
        DictationService.shared.stop()
        usageLimits.stop()
        capsLock.stop()
        copyMonitor.stop()
        keyNotices.stop()
        downloads.stop()
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        screenObserver = nil
        if let spaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver) }
        spaceObserver = nil
        lockScreenReturn?.cancel()
        if let panel { space.remove(panel) }
        if let effectsPanel { space.remove(effectsPanel) }
        space.destroy()
        if let panel { lockSpace?.remove(panel) }
        lockSpace?.destroy()
    }

    /// Oculta o vuelve a mostrar el panel del notch (p. ej. mientras el overlay de pantalla bloqueada está activo).
    func setHidden(_ hidden: Bool) {
        guard let panel else { return }
        isHiddenByOverlay = hidden
        // Con Face ID a la vista, el notch se queda en la pantalla bloqueada; al irse decide (leaveLockScreen).
        if isOnLockScreen {
            if hidden, let effectsPanel {
                space.remove(effectsPanel)
                effectsPanel.orderOut(nil)
            }
            return
        }
        if hidden {
            space.remove(panel)
            panel.orderOut(nil)
            if let effectsPanel {
                space.remove(effectsPanel)
                effectsPanel.orderOut(nil)
            }
        } else {
            reposition()
            panel.orderFrontRegardless()
            // Al volver a mostrarse, macOS la mete otra vez en todos los escritorios: hay que sacarla.
            space.moveExclusively(panel)
            if let effectsPanel {
                effectsPanel.orderFrontRegardless()
                space.moveExclusively(effectsPanel)
            }
        }
    }

    /// Face ID en la pantalla bloqueada (FaceIDController).
    func showFaceID(_ presentation: FaceIDPresentation?) {
        if let presentation, presentation.isShown, presentation.isLocked {
            enterLockScreen()
        } else if presentation?.isShown == true {
            // Ya desbloqueada: la animación termina en el notch del escritorio.
            lockScreenReturn?.cancel()
            leaveLockScreen()
        } else if isOnLockScreen {
            // Después de que el notch se recoja.
            lockScreenReturn?.cancel()
            lockScreenReturn = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(900))
                guard !Task.isCancelled else { return }
                self?.leaveLockScreen()
            }
        }
        model.faceIDChanged(presentation)
    }

    /// Lleva el notch al Space de la pantalla bloqueada, por encima del login de macOS (como el
    /// reproductor). No toma el teclado: el campo de la contraseña sigue recibiendo lo que escribes.
    private func enterLockScreen() {
        lockScreenReturn?.cancel()
        guard let panel, !isOnLockScreen else { return }
        isOnLockScreen = true
        let lockSpace = self.lockSpace ?? NotchSpace(level: NotchSpace.lockScreenLevel)
        self.lockSpace = lockSpace
        reposition()
        // Ojo: no tocar `ignoresMouseEvents`. Ponerlo en `false` (aunque sea "volver" a false) hace que
        // la ventana entera, lo transparente incluido, se trague los clics de lo que hay debajo.
        // Encima del reproductor a pantalla completa (que va en `.screenSaver`).
        normalLevel = panel.level
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
        panel.orderFrontRegardless()
        space.remove(panel)
        lockSpace.moveExclusively(panel)
    }

    /// Lo devuelve a su Space (u oculto, si el reproductor de la pantalla bloqueada sigue a la vista).
    private func leaveLockScreen() {
        guard let panel, isOnLockScreen else { return }
        isOnLockScreen = false
        lockSpace?.remove(panel)
        if let normalLevel { panel.level = normalLevel }
        if isHiddenByOverlay {
            panel.orderOut(nil)
        } else {
            panel.orderFrontRegardless()
            space.moveExclusively(panel)
            if let effectsPanel {
                effectsPanel.orderFrontRegardless()
                space.moveExclusively(effectsPanel)
            }
        }
    }

    /// La bienvenida: «hello» escribiéndose en una tarjeta que crece del notch.
    func showWelcome() {
        model.showWelcome()
    }

    func show() {
        let panel = NotchPanel(contentRect: NSRect(origin: .zero, size: Self.windowSize))
        let host = FixedSizeHost(size: Self.windowSize, rootView: NotchContainerView(model: model))
        panel.contentView = host
        panel.onScroll = { [weak self, weak host] event in
            guard let self, let host else { return }
            // AppKit mide desde abajo; SwiftUI (.global), desde arriba.
            let point = event.locationInWindow
            self.swipe.handle(event, at: CGPoint(x: point.x, y: host.bounds.height - point.y), model: self.model)
        }
        self.panel = panel
        // Escribir una respuesta en el notch: el panel toma el teclado solo mientras tanto.
        model.onKeyboardChange = { [weak panel] typing in panel?.acceptsKeyboard = typing }
        panel.onResignKey = { [weak self] in self?.model.setTyping(false) }

        // Efectos de luz: una ventana aparte, del tamaño de la pantalla, justo debajo del notch.
        let effects = NotchPanel(contentRect: .zero)
        effects.ignoresMouseEvents = true
        effects.level = NSWindow.Level(rawValue: panel.level.rawValue - 1)
        effects.contentView = FixedSizeHost(rootView: NotchEffectsView(model: model))
        effectsPanel = effects

        reposition()
        effects.orderFrontRegardless()
        space.moveExclusively(effects)
        panel.orderFrontRegardless()
        // Fijo sobre el notch físico al cambiar de escritorio (ver NotchSpace).
        space.moveExclusively(panel)
        // macOS a veces la vuelve a meter en los escritorios (al crear uno de pantalla completa, por
        // ejemplo) y entonces se desliza con el cambio de escritorio. Se corrige en cada cambio.
        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let panel = self.panel, panel.isVisible, !self.isOnLockScreen else { return }
                self.space.moveExclusively(panel)
                if let effects = self.effectsPanel { self.space.moveExclusively(effects) }
            }
        }

        startFileDragDetection()

        volume.onChange = { [weak self] level, muted in
            self?.model.showLevel(NotchLevel(kind: .volume, value: level, isMuted: muted))
        }
        volume.start()
        brightness.onChange = { [weak self] level in
            self?.model.showLevel(NotchLevel(kind: .brightness, value: level))
        }
        brightness.start()
        keyboardLight.onChange = { [weak self] level in
            self?.model.showLevel(NotchLevel(kind: .keyboard, value: level))
        }
        keyboardLight.start()
        startMediaKeys()
        battery.onPluggedIn = { [weak self] fraction in
            self?.model.showCharge(fraction)
        }
        battery.onLowBattery = { [weak self] fraction in
            self?.model.showBatteryAlert(.lowBattery, fraction)
        }
        battery.onLowPowerEnabled = { [weak self] fraction in
            self?.model.showBatteryAlert(.lowPower, fraction)
        }
        battery.onFull = { [weak self] fraction in
            self?.model.showFullBattery(fraction)
        }
        battery.start()
        screenRecording.onChange = { [weak self] since in
            self?.model.recordingChanged(since)
        }
        hotspot.onChange = { [weak self] active in
            self?.model.hotspotChanged(active ? HotspotActivity(battery: self?.hotspot.battery) : nil)
        }
        hotspot.onBattery = { [weak self] level in
            guard let self, self.hotspot.isActive else { return }
            self.model.hotspotChanged(HotspotActivity(battery: level))
        }
        headphones.onConnect = { [weak self] device in
            self?.model.showHeadphones(device)
        }
        DictationService.shared.onChange = { [weak self] phase in
            self?.model.dictationChanged(phase)
        }
        updateSystemMonitors()
        usageLimits.onThreshold = { [weak self] notice in
            self?.model.showUsageLimit(notice) ?? false
        }
        usageLimits.start()
        capsLock.onChange = { [weak self] isOn in
            self?.model.showCapsLock(isOn)
        }
        capsLock.start()
        copyMonitor.onCopy = { [weak self] copied in
            self?.model.showCopied(copied)
        }
        copyMonitor.start()
        keyNotices.onPaste = { [weak self] in
            self?.copyMonitor.read { content in self?.model.showPasted(content) }
        }
        keyNotices.onShiftTap = { [weak self] isRight in
            self?.model.showShift(isRight: isRight)
        }
        downloads.onChange = { [weak self] activity in
            self?.model.downloadChanged(activity)
        }
        downloads.onFinished = { [weak self] file in
            self?.model.downloadFinished(file)
        }
        updateDownloads()
        #if DEBUG
        startSimulation()
        #endif
        clearShelfObserver = NotificationCenter.default.addObserver(
            forName: NotchSettings.clearShelfNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.model.shelf.removeAll() }
        }

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.reposition() }
        }
    }

    private func reposition() {
        guard let panel, let screen = Self.preferredScreen() else { return }
        model.notchSize = NotchGeometry.notchSize(on: screen)
        let frame = screen.frame
        let origin = NSPoint(
            x: frame.midX - Self.windowSize.width / 2,
            y: frame.maxY - Self.windowSize.height + NotchGeometry.topOverflow
        )
        panel.setFrameOrigin(origin)
        // Si hay otra pantalla encima (monitor externo acomodado arriba), la franja que sobresale
        // se vería en su borde de abajo.
        let strip = NSRect(x: origin.x, y: frame.maxY, width: Self.windowSize.width, height: NotchGeometry.topOverflow)
        model.hidesTopOverflow = NSScreen.screens.contains { $0 != screen && $0.frame.intersects(strip) }
        effectsPanel?.setFrame(frame, display: false)
    }

    // MARK: - Teclas de volumen y brillo

    private func startMediaKeys() {
        updateMediaKeys()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.updateMediaKeys()
                self?.updateDownloads()
                self?.updateSystemMonitors()
            }
        }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        mediaKeysTimer = timer
    }

    private func updateMediaKeys() {
        if NotchSettings.pasteHUDEnabled || NotchSettings.shiftHUDEnabled {
            keyNotices.start()
        } else {
            keyNotices.stop()
        }
        if NotchSettings.levelHUDEnabled, MediaKeyInterceptor.hasAccess {
            mediaKeys.start()
        } else {
            mediaKeys.stop()
        }
    }

    /// Solo se miran las descargas si se van a mostrar. Va con el mismo temporizador que las teclas,
    /// porque depende de los ajustes.
    /// Prende o apaga la grabación, el hotspot, los audífonos y el dictado según Ajustes (se revisa cada segundo).
    private func updateSystemMonitors() {
        if NotchSettings.screenRecording { screenRecording.start() } else { screenRecording.stop() }
        if NotchSettings.hotspot { hotspot.start() } else { hotspot.stop() }
        if NotchSettings.headphones { headphones.start() } else { headphones.stop() }
        DictationService.shared.update()
    }

    private func updateDownloads() {
        if NotchSettings.downloadsEnabled, !NotchSettings.lightMode {
            downloads.start()
        } else {
            downloads.stop()
        }
    }

    /// Hace lo que haría macOS con la tecla y lo muestra en el notch. `false` deja que la maneje
    /// macOS: cuando el notch no puede mostrarlo o la salida o la pantalla no se dejan cambiar.
    private func handle(_ press: MediaKeyPress) -> Bool {
        guard NotchSettings.levelHUDEnabled, panel?.isVisible == true,
              model.state == .closed, !model.isFileDragActive else { return false }
        let shift = press.modifiers.contains(.shift)
        let option = press.modifiers.contains(.option)
        // ⌥ sola con estas teclas abre sus ajustes de macOS.
        if option, !shift { return false }
        // ⌥⇧: pasos cuatro veces más finos.
        let steps: Float = option && shift ? 64 : 16

        switch press.key {
        case .volumeUp, .volumeDown:
            guard volume.canSetVolume else { return false }
            guard press.isDown else { return true }
            volume.setVolume(Self.step(volume.volume, up: press.key == .volumeUp, steps: steps))
            showVolume()
            // ⇧ invierte el sonido de confirmación.
            playVolumeFeedback(inverted: shift && !option)
        case .mute:
            guard volume.canMute else { return false }
            guard press.isDown, !press.isRepeat else { return true }
            volume.setMuted(!volume.isMuted)
            showVolume()
        case .brightnessUp, .brightnessDown:
            guard let current = brightness.current else { return false }
            guard press.isDown else { return true }
            let target = Self.step(current, up: press.key == .brightnessUp, steps: steps)
            guard brightness.set(target) else { return false }
            model.showLevel(NotchLevel(kind: .brightness, value: target), fromKeys: true)
        case .keyboardUp, .keyboardDown, .keyboardToggle:
            // Con light mode no hay luz para el teclado: su aviso lo muestra macOS.
            guard !NotchSettings.lightMode, let current = keyboardLight.current else { return false }
            guard press.isDown else { return true }
            let target: Float
            if press.key == .keyboardToggle {
                if current > 0 { keyboardLightBeforeOff = current }
                target = current > 0 ? 0 : keyboardLightBeforeOff
            } else {
                target = Self.step(current, up: press.key == .keyboardUp, steps: steps)
            }
            guard keyboardLight.set(target) else { return false }
            model.showLevel(NotchLevel(kind: .keyboard, value: target), fromKeys: true)
        }
        return true
    }

    /// El paso siguiente de la escala, con holgura para las salidas que redondean el valor.
    private static func step(_ value: Float, up: Bool, steps: Float) -> Float {
        let position = value * steps
        let next = up ? (position + 0.1).rounded(.down) + 1 : (position - 0.1).rounded(.up) - 1
        return min(1, max(0, next / steps))
    }

    private func showVolume() {
        model.showLevel(NotchLevel(kind: .volume, value: volume.volume, isMuted: volume.isMuted), fromKeys: true)
    }

    /// El «pop» de macOS al cambiar el volumen, si lo tienes prendido en Ajustes del Sistema → Sonido.
    /// Con el clic de Notchly prendido ya suena ese.
    private func playVolumeFeedback(inverted: Bool) {
        let enabled = UserDefaults.standard.integer(forKey: "com.apple.sound.beep.feedback") == 1
        guard !NotchSettings.levelClick, enabled != inverted, SoundSilence.allowsLevelClick(brightness: false) else { return }
        volumeFeedback?.stop()
        volumeFeedback?.play()
    }

    /// La pantalla con notch si hay una; si no, la principal.
    private static func preferredScreen() -> NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main
    }

    /// Arrastrar un archivo cerca del notch lo abre en el shelf (ver FileDragDetector).
    private func startFileDragDetection() {
        fileDrag.zone = { [weak self] in
            // La misma pantalla donde se pone el notch: `panel.screen` puede ser otra con un monitor
            // externo (el panel sobresale por arriba de la pantalla).
            guard let self, let screen = Self.preferredScreen() else { return .null }
            // El notch físico con un margen, para que sea fácil apuntarle con un archivo en la mano.
            let notch = self.model.notchSize
            let margin = CGSize(width: 60, height: 30)
            return CGRect(x: screen.frame.midX - notch.width / 2 - margin.width,
                          y: screen.frame.maxY - notch.height - margin.height,
                          width: notch.width + 2 * margin.width,
                          height: notch.height + margin.height)
        }
        fileDrag.isDraggingFromShelf = { [weak self] in self?.model.shelf.isDraggingOut ?? false }
        fileDrag.onEnterZone = { [weak self] in self?.model.fileDragEnteredNotch() }
        fileDrag.onDragEnded = { [weak self] in self?.model.fileDragEnded() }
        fileDrag.onMouseUp = { [weak self] in self?.model.shelf.isDraggingOut = false }
        fileDrag.start()
    }

    #if DEBUG
    /// Solo en Debug: tools/simulate.sh manda una notificación y aquí se dispara el aviso, para ver
    /// las animaciones sin tener que subir el volumen, descargar la batería ni cambiar de canción.
    private func startSimulation() {
        simulationObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.notchly.simulate"), object: nil, queue: .main
        ) { [weak self] note in
            let event = note.userInfo?["event"] as? String ?? ""
            let value = (note.userInfo?["value"] as? String).flatMap(Float.init)
            MainActor.assumeIsolated { self?.simulate(event, value: value) }
        }
    }

    private func simulate(_ event: String, value: Float?) {
        switch event {
        case "volume": model.showLevel(NotchLevel(kind: .volume, value: value ?? 0.6))
        case "brightness": model.showLevel(NotchLevel(kind: .brightness, value: value ?? 0.7))
        case "keyboard": model.showLevel(NotchLevel(kind: .keyboard, value: value ?? 0.5))
        case "charge": model.showCharge(value ?? 0.64)
        case "lowbattery": model.showBatteryAlert(.lowBattery, value ?? 0.2)
        case "lowpower": model.showBatteryAlert(.lowPower, value ?? 0.35)
        case "fullbattery": model.showFullBattery(value ?? 1)
        case "recording":
            model.recordingChanged(model.recordingSince == nil ? Date().addingTimeInterval(-8) : nil)
        case "hotspot":
            model.hotspotChanged(model.hotspot == nil ? HotspotActivity(battery: value.map { Int($0 * 100) } ?? 78) : nil)
        case "headphones": simulateHeadphones(Int(value ?? 0))
        case "dictation":  // transcribe el audio de `defaults write com.notchly.Notchly dictationTestFile`,
                           // sin escribirlo en ninguna app: lo deja en un .txt al lado
            let file = URL(fileURLWithPath: UserDefaults.standard.string(forKey: "dictationTestFile") ?? "")
            Task {
                let text = await DictationService.shared.simulate(file: file, isSlow: value == 1)
                try? text.write(to: file.appendingPathExtension("txt"), atomically: true, encoding: .utf8)
            }
        case "dictationfail": Task { await DictationService.shared.simulateFailure(value == 1 ? .noMicrophone : value == 2 ? .notUnderstood : .failed) }
        case "faceid": simulateFaceID(success: true)
        case "faceidfail": simulateFaceID(success: false)
        case "usage80":
            model.showUsageLimit(UsageLimitNotice(agent: .claude, usedPercent: 82, resetsAt: .now + 4_320, windowLabel: "5h"))
        case "usage90":
            model.showUsageLimit(UsageLimitNotice(agent: .codex, usedPercent: 91, resetsAt: .now + 2_700, windowLabel: "5h"))
        case "usagelimit":
            model.showUsageLimit(UsageLimitNotice(agent: .claude, usedPercent: 100, resetsAt: .now + 3_120, windowLabel: "5h"))
        case "usageback":
            model.showUsageLimit(.back(.claude, windowLabel: "5h"))
        case "capslockon": model.showCapsLock(true)
        case "capslockoff": model.showCapsLock(false)
        case "copytext": model.showCopied(.text)
        case "paste": model.showPasted(.text)
        case "shift": model.showShift(isRight: false)
        case "mute": model.showLevel(NotchLevel(kind: .volume, value: 0.5, isMuted: true))
        case "copyimage":
            let thumbnail = NSImage(systemSymbolName: "mountain.2.fill", accessibilityDescription: nil) ?? NSImage()
            model.showCopied(.image(thumbnail))
        case "screensleep", "screenwake":  // los mismos avisos que manda macOS, sin apagar la pantalla
            NSWorkspace.shared.notificationCenter.post(
                name: event == "screensleep" ? NSWorkspace.screensDidSleepNotification
                                             : NSWorkspace.screensDidWakeNotification,
                object: NSWorkspace.shared)
        case "welcome": model.showWelcome()
        case "settings":  // el valor es el número de la sección, desde 0
            let panes = SettingsPane.allCases
            SettingsWindowController.shared.show(pane: panes[min(max(Int(value ?? 0), 0), panes.count - 1)])
        case "open":  // el valor es el número del área, desde 0
            model.open(NotchTab(rawValue: Int(value ?? 0)) ?? .music)
        case "close": Task { await model.close() }
        case "track": model.simulateTrackChange()
        case "download": simulateDownload()
        case "agentdone": model.agents.onAlert?(AgentAlert(sessionID: "simulated", kind: .done))
        case "agenterror": model.agents.onAlert?(AgentAlert(sessionID: "simulated", kind: .error))
        case "agentwaiting": model.agents.onAlert?(AgentAlert(sessionID: "simulated", kind: .waiting))
        default: NSLog("Notchly simulate: evento desconocido «%@»", event)
        }
    }

    /// Unos audífonos de mentira que se conectan, con la foto que macOS tiene de cada modelo. El valor
    /// elige cuál (tools/simular-audifonos.sh); el estilo es el de Ajustes.
    private func simulateHeadphones(_ index: Int) {
        let samples: [HeadphonesActivity] = [
            HeadphonesActivity(name: "AirPods Pro", productID: 0x2027, battery: 84),
            HeadphonesActivity(name: "AirPods Max", productID: 0x201F, colorID: 0x14, battery: 62),
            HeadphonesActivity(name: "Beats Studio Pro", productID: 0x2017, colorID: 0x01, battery: 41),
            HeadphonesActivity(name: "AirPods 4", productID: 0x2019, battery: 15),
            HeadphonesActivity(name: "AirPods", productID: 0x2036, battery: 100),
            HeadphonesActivity(name: "Sebastian's Beats Studio Pro", productID: 0x2017, colorID: 0x04, battery: nil),
            HeadphonesActivity(name: "Sony WH-1000XM5", productID: nil, battery: 70),
        ]
        var device = samples[min(max(index, 0), samples.count - 1)]
        device.kind = .from(productID: device.productID, name: device.name)
        model.showHeadphones(device)
    }

    /// Un escaneo de Face ID de mentira con el estilo de Ajustes: busca, pide parpadear y te reconoce
    /// (o no).
    private func simulateFaceID(success: Bool) {
        let style = NotchSettings.faceIDStyle
        Task { [weak self] in
            self?.model.faceIDChanged(FaceIDPresentation(phase: .searching, style: style))
            try? await Task.sleep(for: .seconds(1.6))
            self?.model.faceIDChanged(FaceIDPresentation(phase: success ? .blink : .searching, style: style))
            try? await Task.sleep(for: .seconds(1.2))
            self?.model.faceIDChanged(FaceIDPresentation(phase: success ? .matched : .failed, style: style))
            try? await Task.sleep(for: .seconds(1.8))
            self?.model.faceIDChanged(nil)
        }
    }

    /// Una descarga de mentira: avanza, llega al 100 % y sale la tarjeta.
    private func simulateDownload() {
        let id = UUID()
        Task { [weak self] in
            for step in 0...20 {
                let fraction = 0.6 + 0.02 * Double(step)
                self?.model.downloadChanged(DownloadActivity(id: id, fraction: fraction))
                try? await Task.sleep(for: .milliseconds(250))
            }
            self?.model.downloadChanged(DownloadActivity(id: id, fraction: 1, isComplete: true))
            try? await Task.sleep(for: .milliseconds(900))
            self?.model.downloadFinished(FinishedDownload(
                id: id, name: "Dunes.jpg", size: 1_600_000, folder: "Downloads",
                thumbnail: NSImage(contentsOfFile: "/System/Library/CoreServices/DefaultDesktop.heic")))
            self?.model.downloadChanged(nil)
        }
    }
    #endif
}
