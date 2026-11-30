import AppKit
import SwiftUI

/// Crea el panel, lo coloca centrado arriba de la pantalla y lo reubica si cambian las pantallas.
@MainActor
final class NotchWindowController {
    /// Tamaño fijo de la ventana: el notch abierto más grande + margen para la sombra.
    /// Incluye la franja que sobresale por encima de la pantalla (NotchGeometry.topOverflow).
    static let windowSize = CGSize(width: 640, height: 260 + NotchGeometry.topOverflow)

    private let model: NotchViewModel
    private var panel: NotchPanel?
    /// Ventana de los efectos de luz (NotchEffectsView): toda la pantalla, debajo del notch, sin clics.
    private var effectsPanel: NotchPanel?
    private var screenObserver: NSObjectProtocol?
    private let space = NotchSpace()
    private let swipe = TabSwipeDetector()
    private let fileDrag = FileDragDetector()
    private var clearShelfObserver: NSObjectProtocol?
    private var spaceObserver: NSObjectProtocol?
    /// Cambios de volumen y brillo, y el momento de conectar el cargador, para mostrarlos en el notch.
    private let volume = SystemVolumeService()
    private let brightness = BrightnessService()
    private let battery = BatteryService()
    /// Caps Lock activado o desactivado, y texto o imágenes copiados, para avisar en el notch.
    private let capsLock = CapsLockMonitor()
    private let copyMonitor = CopyMonitor()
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
        battery.stop()
        capsLock.stop()
        copyMonitor.stop()
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        screenObserver = nil
        if let spaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver) }
        spaceObserver = nil
        if let panel { space.remove(panel) }
        if let effectsPanel { space.remove(effectsPanel) }
        space.destroy()
    }

    /// Oculta o vuelve a mostrar el panel del notch (p. ej. mientras el overlay de pantalla bloqueada está activo).
    func setHidden(_ hidden: Bool) {
        guard let panel else { return }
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

    func show() {
        let panel = NotchPanel(contentRect: NSRect(origin: .zero, size: Self.windowSize))
        let hosting = NSHostingView(rootView: NotchContainerView(model: model))
        hosting.frame = NSRect(origin: .zero, size: Self.windowSize)
        panel.contentView = hosting
        panel.onScroll = { [weak self, weak hosting] event in
            guard let self, let hosting else { return }
            // AppKit mide desde abajo; SwiftUI (.global), desde arriba.
            let point = event.locationInWindow
            self.swipe.handle(event, at: CGPoint(x: point.x, y: hosting.bounds.height - point.y), model: self.model)
        }
        self.panel = panel

        // Efectos de luz: una ventana aparte, del tamaño de la pantalla, justo debajo del notch.
        let effects = NotchPanel(contentRect: .zero)
        effects.ignoresMouseEvents = true
        effects.level = NSWindow.Level(rawValue: panel.level.rawValue - 1)
        effects.contentView = NSHostingView(rootView: NotchEffectsView(model: model))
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
                guard let self, let panel = self.panel, panel.isVisible else { return }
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
        battery.onPluggedIn = { [weak self] fraction in
            self?.model.showCharge(fraction)
        }
        battery.onLowBattery = { [weak self] fraction in
            self?.model.showBatteryAlert(.lowBattery, fraction)
        }
        battery.onLowPowerEnabled = { [weak self] fraction in
            self?.model.showBatteryAlert(.lowPower, fraction)
        }
        battery.start()
        capsLock.onChange = { [weak self] isOn in
            self?.model.showCapsLock(isOn)
        }
        capsLock.start()
        copyMonitor.onCopy = { [weak self] copied in
            self?.model.showCopied(copied)
        }
        copyMonitor.start()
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
        panel.setFrameOrigin(NSPoint(
            x: frame.midX - Self.windowSize.width / 2,
            y: frame.maxY - Self.windowSize.height + NotchGeometry.topOverflow
        ))
        effectsPanel?.setFrame(frame, display: false)
    }

    /// La pantalla con notch si hay una; si no, la principal.
    private static func preferredScreen() -> NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main
    }

    /// Arrastrar un archivo cerca del notch lo abre en el shelf (ver FileDragDetector).
    private func startFileDragDetection() {
        fileDrag.zone = { [weak self] in
            guard let self, let screen = self.panel?.screen ?? NSScreen.main else { return .null }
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
        case "charge": model.showCharge(value ?? 0.64)
        case "lowbattery": model.showBatteryAlert(.lowBattery, value ?? 0.2)
        case "lowpower": model.showBatteryAlert(.lowPower, value ?? 0.35)
        case "capslockon": model.showCapsLock(true)
        case "capslockoff": model.showCapsLock(false)
        case "copytext": model.showCopied(.text)
        case "copyimage":
            let thumbnail = NSImage(systemSymbolName: "mountain.2.fill", accessibilityDescription: nil) ?? NSImage()
            model.showCopied(.image(thumbnail))
        case "track": model.simulateTrackChange()
        case "agentdone": model.agents.onAlert?(AgentAlert(sessionID: "simulated", kind: .done))
        case "agenterror": model.agents.onAlert?(AgentAlert(sessionID: "simulated", kind: .error))
        case "agentwaiting": model.agents.onAlert?(AgentAlert(sessionID: "simulated", kind: .waiting))
        default: NSLog("Notchly simulate: evento desconocido «%@»", event)
        }
    }
    #endif
}
