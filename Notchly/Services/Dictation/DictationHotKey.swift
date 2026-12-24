import AppKit

/// La tecla que se mantiene apretada para dictar.
enum DictationKey: String, CaseIterable, Identifiable {
    case rightCommand, rightOption

    var id: String { rawValue }
    var name: String {
        switch self {
        case .rightCommand: "Right ⌘"
        case .rightOption: "Right ⌥"
        }
    }
    var keyCode: UInt16 {
        switch self {
        case .rightCommand: 54
        case .rightOption: 61
        }
    }
}

/// Avisa cuando aprietas y sueltas la tecla de dictar, en cualquier app. Solo mira: la tecla sigue
/// funcionando en los atajos. Necesita Accesibilidad, como KeyNoticeMonitor.
@MainActor
final class DictationHotKey {
    var onPress: (() -> Void)?
    var onRelease: (() -> Void)?
    /// Apretaste otra tecla o hiciste clic con la de dictar abajo: era un atajo, no un dictado.
    var onInterrupt: (() -> Void)?

    private var monitors: [Any] = []
    private var isHeld = false
    private static let modifiers: NSEvent.ModifierFlags = [.command, .option, .control, .shift]

    func start() {
        guard monitors.isEmpty, AXIsProcessTrusted() else { return }
        let events: NSEvent.EventTypeMask = [.flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown]
        // El global no ve las teclas que recibe Notchly (sus Ajustes): para eso está el local.
        if let global = NSEvent.addGlobalMonitorForEvents(matching: events, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
        }) { monitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: events, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
            return event
        }) { monitors.append(local) }
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        if isHeld {
            isHeld = false
            onInterrupt?()
        }
    }

    private func handle(_ event: NSEvent) {
        guard event.type == .flagsChanged else {
            if isHeld {
                isHeld = false
                onInterrupt?()
            }
            return
        }
        let key = NotchSettings.dictationKey
        let isDown = KeyCodeMap.deviceMask(for: key.keyCode).map { UInt64(event.modifierFlags.rawValue) & $0 != 0 } ?? false
        // Con otra tecla modificadora a la vez es un atajo (⌘⇧…).
        let isAlone = event.modifierFlags.intersection(Self.modifiers) == (key == .rightCommand ? .command : .option)
        if !isHeld {
            guard event.keyCode == key.keyCode, isDown, isAlone else { return }
            isHeld = true
            onPress?()
        } else if !isDown {
            isHeld = false
            onRelease?()
        } else if !isAlone {
            isHeld = false
            onInterrupt?()
        }
    }
}
