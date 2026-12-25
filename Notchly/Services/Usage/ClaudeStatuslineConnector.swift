import Foundation

/// Conecta (o desconecta) el helper de Notchly como statusline de Claude Code, para que le llegue el uso
/// de los límites (`rate_limits`): Claude Code solo se lo pasa a su statusline.
///
/// Se pone delante de la que ya tienes, que sigue funcionando igual (ver `notchly-hook.c`):
/// `"…/notchly-hook" statusline '<tu comando de antes>'`.
///
/// Cuida el `~/.claude/settings.json`:
/// - Solo cambia el texto del comando de `statusLine` (o agrega la clave si no hay): el resto del archivo,
///   con su orden y su formato, queda tal cual.
/// - Antes de tocarlo guarda una copia (`settings.json.notchly-statusline-backup`).
/// - Revisa que el resultado siga siendo un JSON válido con el comando esperado antes de escribirlo.
/// - Al desconectar deja el archivo exactamente como estaba (guarda lo que cambió en `usage/`).
enum ClaudeStatuslineConnector {
    enum Status: Equatable {
        case claudeNotFound
        case notConnected
        case connected
        case unreadable
    }

    enum Failure: LocalizedError {
        case unreadable
        case notRestorable(backup: String)
        case unexpectedResult

        var errorDescription: String? {
            switch self {
            case .unreadable: "Couldn't read Claude Code's settings.json."
            case .notRestorable(let backup): "Couldn't restore it automatically. Your original is in \(backup)."
            case .unexpectedResult: "The change didn't look right, so nothing was written."
            }
        }
    }

    static var settingsURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json")
    }

    /// Lo que se cambió, para deshacerlo igual: o el texto del comando de antes, o lo que se insertó.
    private struct Change: Codable {
        var replacedLiteral: String?
        var insertedText: String?
    }

    private static var changeURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("com.notchly.Notchly/usage/claude-statusline-change.json")
    }

    // MARK: - Estado

    static func status(settings: URL = settingsURL, helper: String = AgentHookInstaller.helperURL.path) -> Status {
        let fm = FileManager.default
        guard fm.fileExists(atPath: settings.deletingLastPathComponent().path) else { return .claudeNotFound }
        guard fm.fileExists(atPath: settings.path) else { return .notConnected }
        guard let data = try? Data(contentsOf: settings),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return .unreadable }
        let command = (root["statusLine"] as? [String: Any])?["command"] as? String
        return command?.hasPrefix(connectedPrefix(helper)) == true ? .connected : .notConnected
    }

    private static func connectedPrefix(_ helper: String) -> String { "\"\(helper)\" statusline" }

    // MARK: - Conectar

    static func connect(settings: URL = settingsURL, helper: String = AgentHookInstaller.helperURL.path,
                        changeFile: URL? = nil) throws {
        let original = try Data(contentsOf: settings)
        guard (try? JSONSerialization.jsonObject(with: original)) is [String: Any] else { throw Failure.unreadable }
        var bytes = [UInt8](original)

        // Una copia, la primera vez: así la que se guarda es la tuya de antes, no una ya conectada.
        let backup = settings.appendingPathExtension("notchly-statusline-backup")
        if !FileManager.default.fileExists(atPath: backup.path) { try original.write(to: backup) }

        let current = JSONScan.statusLineCommand(in: bytes)
        let newCommand: String
        var change = Change()
        if let current {
            let previous = (try? JSONSerialization.jsonObject(with: Data(bytes[current]),
                                                              options: [.fragmentsAllowed])) as? String ?? ""
            if previous.hasPrefix(connectedPrefix(helper)) { return }  // ya está
            newCommand = "\(connectedPrefix(helper)) \(shellQuote(previous))"
            change.replacedLiteral = String(decoding: bytes[current], as: UTF8.self)
            bytes.replaceSubrange(current, with: Array(jsonLiteral(newCommand).utf8))
        } else {
            newCommand = connectedPrefix(helper)
            guard let open = JSONScan.rootOpeningBrace(in: bytes) else { throw Failure.unreadable }
            let isEmpty = JSONScan.nextNonWhitespace(in: bytes, after: open).map { bytes[$0] == UInt8(ascii: "}") } ?? true
            let inserted = "\n  \"statusLine\": {\n    \"type\": \"command\",\n    \"command\": \(jsonLiteral(newCommand))\n  }"
                + (isEmpty ? "\n" : ",")
            change.insertedText = inserted
            bytes.insert(contentsOf: Array(inserted.utf8), at: open + 1)
        }

        // Que siga siendo JSON y que diga lo esperado, antes de escribir nada.
        guard let result = try? JSONSerialization.jsonObject(with: Data(bytes)) as? [String: Any],
              (result["statusLine"] as? [String: Any])?["command"] as? String == newCommand
        else { throw Failure.unexpectedResult }

        let changeURL = changeFile ?? Self.changeURL
        try FileManager.default.createDirectory(at: changeURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(change).write(to: changeURL, options: .atomic)
        try Data(bytes).write(to: settings, options: .atomic)
    }

    // MARK: - Desconectar

    static func disconnect(settings: URL = settingsURL, helper: String = AgentHookInstaller.helperURL.path,
                           changeFile: URL? = nil) throws {
        let data = try Data(contentsOf: settings)
        var bytes = [UInt8](data)
        let backup = settings.appendingPathExtension("notchly-statusline-backup").path
        let changeURL = changeFile ?? Self.changeURL
        let change = (try? Data(contentsOf: changeURL)).flatMap { try? JSONDecoder().decode(Change.self, from: $0) }

        if let change, let inserted = change.insertedText {
            // No había statusline: se quita lo que se agregó.
            var text = String(decoding: bytes, as: UTF8.self)
            guard let range = text.range(of: inserted) else { throw Failure.notRestorable(backup: backup) }
            text.removeSubrange(range)
            bytes = Array(text.utf8)
        } else {
            guard let current = JSONScan.statusLineCommand(in: bytes) else { throw Failure.notRestorable(backup: backup) }
            if let literal = change?.replacedLiteral {
                bytes.replaceSubrange(current, with: Array(literal.utf8))
            } else {
                // Sin registro de lo que se cambió: se saca el comando de antes de la propia línea.
                let command = (try? JSONSerialization.jsonObject(with: Data(bytes[current]),
                                                                 options: [.fragmentsAllowed])) as? String ?? ""
                guard command.hasPrefix(connectedPrefix(helper)),
                      let previous = shellUnquote(String(command.dropFirst(connectedPrefix(helper).count)))
                else { throw Failure.notRestorable(backup: backup) }
                bytes.replaceSubrange(current, with: Array(jsonLiteral(previous).utf8))
            }
        }
        guard (try? JSONSerialization.jsonObject(with: Data(bytes))) is [String: Any] else { throw Failure.unexpectedResult }
        try Data(bytes).write(to: settings, options: .atomic)
        try? FileManager.default.removeItem(at: changeURL)
    }

    // MARK: - Texto

    /// Un texto como literal JSON (con comillas), sin escapar las barras.
    static func jsonLiteral(_ text: String) -> String {
        let data = try? JSONSerialization.data(withJSONObject: text, options: [.fragmentsAllowed, .withoutEscapingSlashes])
        return data.map { String(decoding: $0, as: UTF8.self) } ?? "\"\""
    }

    /// `it's` → `'it'\''s'`: el comando de antes va entre comillas simples para el shell.
    static func shellQuote(_ text: String) -> String {
        text.isEmpty ? "" : "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// Lo contrario de `shellQuote`. `nil` si no tiene la forma esperada.
    static func shellUnquote(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return "" }
        guard trimmed.hasPrefix("'"), trimmed.hasSuffix("'"), trimmed.count >= 2 else { return nil }
        return trimmed.dropFirst().dropLast().replacingOccurrences(of: "'\\''", with: "'")
    }
}

// MARK: - Buscar en el JSON sin reescribirlo

/// Recorre el JSON por sus bytes para ubicar el texto del comando de `statusLine` en la raíz (y no un
/// «statusLine» que aparezca dentro de otro texto), sin cambiar nada más.
enum JSONScan {
    private static let quote = UInt8(ascii: "\""), backslash = UInt8(ascii: "\\")
    private static let open = UInt8(ascii: "{"), close = UInt8(ascii: "}")

    static func isSpace(_ byte: UInt8) -> Bool { byte == 0x20 || byte == 0x0A || byte == 0x0D || byte == 0x09 }

    static func nextNonWhitespace(in bytes: [UInt8], after index: Int) -> Int? {
        var i = index + 1
        while i < bytes.count, isSpace(bytes[i]) { i += 1 }
        return i < bytes.count ? i : nil
    }

    static func rootOpeningBrace(in bytes: [UInt8]) -> Int? {
        var i = 0
        while i < bytes.count, isSpace(bytes[i]) { i += 1 }
        // Un BOM al principio no es del JSON.
        if bytes.count >= 3, bytes[0] == 0xEF, bytes[1] == 0xBB, bytes[2] == 0xBF { i = 3 }
        while i < bytes.count, isSpace(bytes[i]) { i += 1 }
        return i < bytes.count && bytes[i] == open ? i : nil
    }

    /// El índice después de la cadena que empieza en `start` (en la comilla de apertura).
    private static func endOfString(in bytes: [UInt8], from start: Int) -> Int? {
        var i = start + 1
        while i < bytes.count {
            if bytes[i] == backslash { i += 2; continue }
            if bytes[i] == quote { return i + 1 }
            i += 1
        }
        return nil
    }

    /// El índice después del valor que empieza en `start`.
    private static func endOfValue(in bytes: [UInt8], from start: Int) -> Int? {
        guard start < bytes.count else { return nil }
        switch bytes[start] {
        case quote:
            return endOfString(in: bytes, from: start)
        case open, UInt8(ascii: "["):
            var depth = 0, i = start
            while i < bytes.count {
                switch bytes[i] {
                case quote:
                    guard let end = endOfString(in: bytes, from: i) else { return nil }
                    i = end
                    continue
                case open, UInt8(ascii: "["): depth += 1
                case close, UInt8(ascii: "]"):
                    depth -= 1
                    if depth == 0 { return i + 1 }
                default: break
                }
                i += 1
            }
            return nil
        default:
            var i = start
            while i < bytes.count, ![UInt8(ascii: ","), close, UInt8(ascii: "]")].contains(bytes[i]), !isSpace(bytes[i]) { i += 1 }
            return i
        }
    }

    /// Las claves de un objeto que empieza en `openIndex`: cada una con dónde empieza y el rango de su valor.
    static func members(of bytes: [UInt8], objectAt openIndex: Int) -> [(key: String, start: Int, value: Range<Int>)] {
        var result: [(String, Int, Range<Int>)] = []
        var i = openIndex + 1
        while true {
            while i < bytes.count, isSpace(bytes[i]) || bytes[i] == UInt8(ascii: ",") { i += 1 }
            guard i < bytes.count, bytes[i] == quote, let keyEnd = endOfString(in: bytes, from: i) else { break }
            let start = i
            let key = String(decoding: bytes[(i + 1)..<(keyEnd - 1)], as: UTF8.self)
            i = keyEnd
            while i < bytes.count, isSpace(bytes[i]) { i += 1 }
            guard i < bytes.count, bytes[i] == UInt8(ascii: ":") else { break }
            i += 1
            while i < bytes.count, isSpace(bytes[i]) { i += 1 }
            guard let end = endOfValue(in: bytes, from: i) else { break }
            result.append((key, start, i..<end))
            i = end
        }
        return result
    }

    /// Los elementos de una lista que empieza en `openIndex`.
    static func elements(of bytes: [UInt8], arrayAt openIndex: Int) -> [Range<Int>] {
        var result: [Range<Int>] = []
        var i = openIndex + 1
        while true {
            while i < bytes.count, isSpace(bytes[i]) || bytes[i] == UInt8(ascii: ",") { i += 1 }
            guard i < bytes.count, bytes[i] != UInt8(ascii: "]"), let end = endOfValue(in: bytes, from: i), end > i
            else { break }
            result.append(i..<end)
            i = end
        }
        return result
    }

    /// El rango (con sus comillas) del texto de `statusLine.command` en la raíz del JSON.
    static func statusLineCommand(in bytes: [UInt8]) -> Range<Int>? {
        guard let root = rootOpeningBrace(in: bytes),
              let statusLine = members(of: bytes, objectAt: root).first(where: { $0.key == "statusLine" }),
              bytes[statusLine.value.lowerBound] == open,
              let command = members(of: bytes, objectAt: statusLine.value.lowerBound).first(where: { $0.key == "command" }),
              bytes[command.value.lowerBound] == quote else { return nil }
        return command.value
    }
}
