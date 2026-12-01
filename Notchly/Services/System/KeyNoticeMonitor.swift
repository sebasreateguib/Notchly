import AppKit

/// Avisa cuando pegas (⌘V) y cuando tocas Shift solo. Usa un monitor global de `NSEvent`, que solo
/// mira (no cambia ni guarda nada) y necesita el permiso de Accesibilidad.
///
/// Shift se usa todo el tiempo para escribir mayúsculas: solo cuenta si lo aprietas y lo sueltas solo,
/// sin ninguna otra tecla, clic ni desplazamiento en el medio.
@MainActor
final class KeyNoticeMonitor {
    var onPaste: (() -> Void)?
    /// `true` si fue el Shift derecho.
    var onShiftTap: ((Bool) -> Void)?

    private var monitor: Any?
    /// El Shift que está apretado solo, y desde cuándo.
    private var shift: (keyCode: UInt16, since: TimeInterval)?
    /// Más largo que esto no es un toque.
    private static let tapLimit: TimeInterval = 0.4
    private static let shiftKeys: Set<UInt16> = [56, 60]

    /// `false` si falta el permiso.
    @discardableResult
    func start() -> Bool {
        guard monitor == nil else { return true }
        guard AXIsProcessTrusted() else { return false }
        let events: NSEvent.EventTypeMask = [.keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown,
                                             .otherMouseDown, .scrollWheel]
        monitor = NSEvent.addGlobalMonitorForEvents(matching: events) { [weak self] event in
            // Solo las teclas tienen código y letra: pedírselos a un clic falla.
            let isKey = event.type == .keyDown || event.type == .flagsChanged
            let seen = Seen(type: event.type, keyCode: isKey ? event.keyCode : 0,
                            letter: event.type == .keyDown ? event.charactersIgnoringModifiers?.lowercased() : nil,
                            isRepeat: event.type == .keyDown && event.isARepeat,
                            modifiers: event.modifierFlags, time: event.timestamp)
            MainActor.assumeIsolated { self?.handle(seen) }
        }
        return monitor != nil
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        shift = nil
    }

    private struct Seen: Sendable {
        let type: NSEvent.EventType
        let keyCode: UInt16
        let letter: String?
        let isRepeat: Bool
        let modifiers: NSEvent.ModifierFlags
        let time: TimeInterval
    }

    private func handle(_ event: Seen) {
        switch event.type {
        case .keyDown:
            shift = nil
            if !event.isRepeat, event.letter == "v", event.modifiers.contains(.command),
               !event.modifiers.contains(.control) {
                onPaste?()
            }
        case .flagsChanged:
            let held = event.modifiers.intersection([.shift, .command, .option, .control, .function])
            if Self.shiftKeys.contains(event.keyCode), held == .shift, shift == nil {
                shift = (event.keyCode, event.time)
            } else {
                if let shift, held.isEmpty, shift.keyCode == event.keyCode,
                   event.time - shift.since < Self.tapLimit {
                    onShiftTap?(event.keyCode == 60)
                }
                shift = nil
            }
        default:
            shift = nil
        }
    }
}
