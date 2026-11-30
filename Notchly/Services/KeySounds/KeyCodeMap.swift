import Foundation

/// Traduce los códigos de tecla de macOS (los `kVK_*` de Carbon) a los nombres que usan los packs
/// de Mechvibes en su `config.json` («KeyA», «Digit1», «ShiftLeft»…). Los nombres son los de
/// `KeyboardEvent.code` del navegador.
enum KeyCodeMap {
    /// El nombre del pack para una tecla, o `nil` si ningún pack la define (Fn, F13…).
    static func name(for keyCode: UInt16) -> String? { names[keyCode] }

    /// Para los modificadores: el bit de `CGEventFlags` que es de ESA tecla (izquierda o derecha).
    /// Las banderas normales (`.maskShift`…) valen para las dos, y con las dos puestas no se sabría
    /// cuál se soltó. Estos bits vienen de IOKit (`NX_DEVICELSHIFTKEYMASK` y compañía).
    static func deviceMask(for keyCode: UInt16) -> UInt64? { modifierMasks[keyCode] }

    private static let modifierMasks: [UInt16: UInt64] = [
        59: 0x0000_0001,  // control izquierdo
        62: 0x0000_2000,  // control derecho
        56: 0x0000_0002,  // shift izquierdo
        60: 0x0000_0004,  // shift derecho
        55: 0x0000_0008,  // comando izquierdo
        54: 0x0000_0010,  // comando derecho
        58: 0x0000_0020,  // option izquierdo
        61: 0x0000_0040,  // option derecho
    ]

    private static let names: [UInt16: String] = [
        // Letras
        0: "KeyA", 1: "KeyS", 2: "KeyD", 3: "KeyF", 4: "KeyH", 5: "KeyG", 6: "KeyZ", 7: "KeyX",
        8: "KeyC", 9: "KeyV", 11: "KeyB", 12: "KeyQ", 13: "KeyW", 14: "KeyE", 15: "KeyR",
        16: "KeyY", 17: "KeyT", 31: "KeyO", 32: "KeyU", 34: "KeyI", 35: "KeyP", 37: "KeyL",
        38: "KeyJ", 40: "KeyK", 45: "KeyN", 46: "KeyM",
        // Números
        18: "Digit1", 19: "Digit2", 20: "Digit3", 21: "Digit4", 22: "Digit6", 23: "Digit5",
        25: "Digit9", 26: "Digit7", 28: "Digit8", 29: "Digit0",
        // Símbolos
        10: "IntlBackslash", 24: "Equal", 27: "Minus", 30: "BracketRight", 33: "BracketLeft",
        39: "Quote", 41: "Semicolon", 42: "Backslash", 43: "Comma", 44: "Slash", 47: "Period",
        50: "Backquote",
        // Edición y navegación
        36: "Enter", 48: "Tab", 49: "Space", 51: "Backspace", 53: "Escape", 117: "Delete",
        114: "Insert", 115: "Home", 116: "PageUp", 119: "End", 121: "PageDown",
        123: "ArrowLeft", 124: "ArrowRight", 125: "ArrowDown", 126: "ArrowUp",
        // Modificadores
        56: "ShiftLeft", 60: "ShiftRight", 59: "ControlLeft", 62: "ControlRight",
        58: "AltLeft", 61: "AltRight", 55: "MetaLeft", 54: "MetaRight", 57: "CapsLock",
        // Teclas de función
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
        101: "F9", 109: "F10", 103: "F11", 111: "F12",
        // Teclado numérico
        82: "Numpad0", 83: "Numpad1", 84: "Numpad2", 85: "Numpad3", 86: "Numpad4",
        87: "Numpad5", 88: "Numpad6", 89: "Numpad7", 91: "Numpad8", 92: "Numpad9",
        65: "NumpadDecimal", 67: "NumpadMultiply", 69: "NumpadAdd", 71: "NumLock",
        75: "NumpadDivide", 76: "NumpadEnter", 78: "NumpadSubtract",
    ]
}
