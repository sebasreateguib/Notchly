import CoreGraphics
import Foundation

/// Escribe un texto donde está el cursor, en cualquier app, como si lo tecleara. No usa el portapapeles:
/// lo que tenías copiado sigue ahí. Necesita Accesibilidad.
enum TextTyper {
    /// Marca los eventos propios, para que el teclado mecánico no suene con ellos.
    static let eventMark: Int64 = 0x4E54_4348
    /// Lo que macOS acepta por evento, en unidades UTF-16.
    private static let chunkLength = 20

    static func type(_ text: String) async {
        let source = CGEventSource(stateID: .privateState)
        for chunk in chunks(of: text) {
            for isDown in [true, false] {
                guard let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: isDown) else { continue }
                // Sin teclas modificadoras: con ⌘ todavía abajo, el texto saldría como atajos.
                event.flags = []
                event.setIntegerValueField(.eventSourceUserData, value: eventMark)
                event.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: chunk)
                event.post(tap: .cghidEventTap)
            }
            try? await Task.sleep(for: .milliseconds(8))
        }
    }

    /// Pedazos cortos, sin partir una letra con tilde ni un emoji.
    static func chunks(of text: String) -> [[UInt16]] {
        var chunks: [[UInt16]] = []
        var current: [UInt16] = []
        for character in text {
            let units = Array(String(character).utf16)
            if !current.isEmpty, current.count + units.count > chunkLength {
                chunks.append(current)
                current = []
            }
            current += units
        }
        if !current.isEmpty { chunks.append(current) }
        return chunks
    }
}
