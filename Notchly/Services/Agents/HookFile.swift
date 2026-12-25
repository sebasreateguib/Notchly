import Foundation

/// Agrega y quita los hooks de Notchly en el JSON de un agente (`~/.claude/settings.json`,
/// `~/.codex/hooks.json`…) sin reescribirlo: el resto del archivo, con su orden y su formato, queda igual.
///
/// Los hooks nuevos van siempre al final de su evento: Codex recuerda cuáles aprobaste por su posición, y
/// ponerlos antes que los tuyos haría que te los pida otra vez.
enum HookFile {
    /// Un hook que Notchly necesita: en qué evento va, con qué argumentos se llama al helper y cómo se escribe.
    struct Entry {
        let event: String
        let role: String  // «claude», «claude PermissionRequest»…
        let json: JSONText
    }

    enum Failure: LocalizedError {
        case unreadable
        case unexpectedResult

        var errorDescription: String? {
            switch self {
            case .unreadable: "The file isn't valid JSON, so nothing was changed."
            case .unexpectedResult: "The change didn't look right, so nothing was written."
            }
        }
    }

    /// Un JSON que se escribe con las claves en el orden dado.
    indirect enum JSONText {
        case text(String)
        case number(Int)
        case bool(Bool)
        case list([JSONText])
        case object([(String, JSONText)])

        /// `unit`: la sangría del archivo; vacía si está todo en una línea.
        func written(unit: String, depth: Int) -> String {
            let line = unit.isEmpty ? "" : "\n" + String(repeating: unit, count: depth + 1)
            let end = unit.isEmpty ? "" : "\n" + String(repeating: unit, count: depth)
            func wrap(_ parts: [String], _ open: String, _ close: String) -> String {
                parts.isEmpty ? open + close : open + parts.map { line + $0 }.joined(separator: ",") + end + close
            }
            switch self {
            case .text(let text): return ClaudeStatuslineConnector.jsonLiteral(text)
            case .number(let number): return String(number)
            case .bool(let value): return value ? "true" : "false"
            case .list(let items):
                // Una lista de textos (`args`) cabe en una línea.
                if items.allSatisfy({ if case .text = $0 { true } else { false } }) {
                    return "[" + items.map { $0.written(unit: unit, depth: 0) }.joined(separator: ", ") + "]"
                }
                return wrap(items.map { $0.written(unit: unit, depth: depth + 1) }, "[", "]")
            case .object(let members):
                return wrap(members.map {
                    "\(ClaudeStatuslineConnector.jsonLiteral($0.0)): \($0.1.written(unit: unit, depth: depth + 1))"
                }, "{", "}")
            }
        }
    }

    // MARK: - Leer

    /// Los hooks de Notchly que ya están: «evento|argumentos». `nil` si el archivo no se entiende.
    static func installed(in data: Data) -> Set<String>? {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        guard let value = root["hooks"] else { return [] }
        guard let hooks = value as? [String: Any] else { return nil }
        var found: Set<String> = []
        for (event, value) in hooks {
            for item in value as? [[String: Any]] ?? [] {
                for handler in item["hooks"] as? [[String: Any]] ?? [item] {
                    if let role = role(of: handler) { found.insert("\(event)|\(role)") }
                }
            }
        }
        return found
    }

    /// Los argumentos con los que un hook llama a `notchly-hook`; `nil` si es de otro programa.
    static func role(of handler: [String: Any]) -> String? {
        guard let command = (handler["exec"] ?? handler["command"]) as? String,
              let helper = command.range(of: "com.notchly.Notchly/bin/notchly-hook") else { return nil }
        // Tiene que ser el programa que se ejecuta, no algo que aparece más adelante en otro comando.
        let before = command[..<helper.lowerBound].drop { $0 == "\"" || $0 == "'" || $0 == " " }
        guard let first = before.first, "/~$".contains(first),
              !before.contains(where: { ";&|\"'\n".contains($0) }) else { return nil }
        let after = command[helper.upperBound...].drop { $0 == "\"" || $0 == "'" }
        let words = after.split(separator: " ").map(String.init) + (handler["args"] as? [String] ?? [])
        return words.joined(separator: " ")
    }

    // MARK: - Agregar

    /// Agrega los que falten. Lo que ya está no se toca.
    static func adding(_ entries: [Entry], to data: Data) throws -> Data {
        guard let present = installed(in: data),
              let before = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw Failure.unreadable }
        let missing = entries.filter { !present.contains("\($0.event)|\($0.role)") }
        guard !missing.isEmpty else { return data }
        var bytes = [UInt8](data)
        let unit = indentation(of: bytes)
        for entry in missing {
            let hooks = try container(named: "hooks", empty: "{}", in: root(of: bytes), depth: 0, bytes: &bytes, unit: unit)
            let event = try container(named: entry.event, empty: "[]", in: hooks, depth: 1, bytes: &bytes, unit: unit)
            let last = JSONScan.elements(of: bytes, arrayAt: event).last?.upperBound
            insert(entry.json.written(unit: unit, depth: 3), in: event, after: last, depth: 2, bytes: &bytes, unit: unit)
        }

        // Antes de escribir nada: que estén todos y que, sin ellos, quede lo mismo que había.
        let result = Data(bytes)
        guard let now = installed(in: result), entries.allSatisfy({ now.contains("\($0.event)|\($0.role)") }),
              let after = try? JSONSerialization.jsonObject(with: result) as? [String: Any],
              NSDictionary(dictionary: others(in: after)).isEqual(to: others(in: before)) else { throw Failure.unexpectedResult }
        return result
    }

    /// El `{` de la raíz.
    private static func root(of bytes: [UInt8]) throws -> Int {
        guard let root = JSONScan.rootOpeningBrace(in: bytes) else { throw Failure.unreadable }
        return root
    }

    /// Dónde empieza el valor de `name` dentro del objeto `parent`; si no está, lo agrega vacío.
    private static func container(named name: String, empty: String, in parent: Int, depth: Int,
                                  bytes: inout [UInt8], unit: String) throws -> Int {
        func find() -> Int? {
            JSONScan.members(of: bytes, objectAt: parent).first { $0.key == name }?.value.lowerBound
        }
        if find() == nil {
            let last = JSONScan.members(of: bytes, objectAt: parent).last?.value.upperBound
            insert("\"\(name)\": \(empty)", in: parent, after: last, depth: depth, bytes: &bytes, unit: unit)
        }
        guard let start = find(), bytes[start] == empty.utf8.first else { throw Failure.unreadable }
        return start
    }

    /// Mete `text` en el objeto o la lista `open`, después de su último elemento.
    private static func insert(_ text: String, in open: Int, after last: Int?, depth: Int,
                               bytes: inout [UInt8], unit: String) {
        let line = unit.isEmpty ? "" : "\n" + String(repeating: unit, count: depth + 1)
        if let last {
            bytes.insert(contentsOf: Array(("," + line + text).utf8), at: last)
        } else {
            let close = JSONScan.nextNonWhitespace(in: bytes, after: open) ?? open + 1
            let end = unit.isEmpty ? "" : "\n" + String(repeating: unit, count: depth)
            bytes.replaceSubrange((open + 1)..<close, with: Array((line + text + end).utf8))
        }
    }

    /// Los espacios (o tabulaciones) con que el archivo empieza su primera línea de adentro.
    private static func indentation(of bytes: [UInt8]) -> String {
        guard let root = JSONScan.rootOpeningBrace(in: bytes),
              let first = JSONScan.nextNonWhitespace(in: bytes, after: root) else { return "  " }
        if bytes[first] == UInt8(ascii: "}") { return "  " }
        let space = bytes[(root + 1)..<first]
        guard let newline = space.lastIndex(of: 0x0A) else { return "" }
        let unit = String(decoding: space[(newline + 1)...], as: UTF8.self)
        return unit.isEmpty ? "  " : unit
    }

    // MARK: - Quitar

    /// Quita todos los de Notchly, también los que se agregaron a mano.
    static func removing(from data: Data) throws -> Data {
        guard let present = installed(in: data),
              let before = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw Failure.unreadable }
        guard !present.isEmpty else { return data }
        var bytes = [UInt8](data)
        while try removeOne(from: &bytes) {}
        // En `settings.json`, un `hooks` vacío sobra. En los archivos que son solo de hooks se queda.
        let members = JSONScan.members(of: bytes, objectAt: try root(of: bytes))
        if members.contains(where: { $0.key != "hooks" && $0.key != "version" }),
           let index = members.firstIndex(where: { $0.key == "hooks" }),
           JSONScan.members(of: bytes, objectAt: members[index].value.lowerBound).isEmpty {
            let start = try root(of: bytes)
            cut(index, of: members.map { $0.start..<$0.value.upperBound }, in: start..<bytes.count, from: &bytes)
        }
        let result = Data(bytes)
        guard installed(in: result)?.isEmpty == true,
              let after = try? JSONSerialization.jsonObject(with: result) as? [String: Any],
              NSDictionary(dictionary: others(in: after)).isEqual(to: others(in: before)) else { throw Failure.unexpectedResult }
        return result
    }

    private static func removeOne(from bytes: inout [UInt8]) throws -> Bool {
        func isOurs(_ range: Range<Int>) -> Bool {
            ((try? JSONSerialization.jsonObject(with: Data(bytes[range]))) as? [String: Any]).flatMap(role) != nil
        }
        let rootMembers = JSONScan.members(of: bytes, objectAt: try root(of: bytes))
        guard let hooks = rootMembers.first(where: { $0.key == "hooks" })?.value.lowerBound else { return false }
        let events = JSONScan.members(of: bytes, objectAt: hooks)
        for (index, event) in events.enumerated() where bytes[event.value.lowerBound] == UInt8(ascii: "[") {
            let items = JSONScan.elements(of: bytes, arrayAt: event.value.lowerBound)
            for (position, item) in items.enumerated() where bytes[item.lowerBound] == UInt8(ascii: "{") {
                // Claude Code, Codex y Grok agrupan los hooks; en Cursor y Copilot van sueltos.
                let group = JSONScan.members(of: bytes, objectAt: item.lowerBound)
                    .first { $0.key == "hooks" && bytes[$0.value.lowerBound] == UInt8(ascii: "[") }?.value
                let handlers = group.map { JSONScan.elements(of: bytes, arrayAt: $0.lowerBound) } ?? []
                if let group, handlers.count > 1 {
                    guard let ours = handlers.firstIndex(where: isOurs) else { continue }
                    cut(ours, of: handlers, in: group, from: &bytes)
                    return true
                }
                guard isOurs(handlers.first ?? item) else { continue }
                if items.count == 1 {
                    // Era lo único del evento: se va el evento entero.
                    let value = rootMembers.first { $0.key == "hooks" }!.value
                    cut(index, of: events.map { $0.start..<$0.value.upperBound }, in: value, from: &bytes)
                } else {
                    cut(position, of: items, in: event.value, from: &bytes)
                }
                return true
            }
        }
        return false
    }

    /// Quita un elemento con su coma. `container`: el rango del objeto o la lista donde está.
    private static func cut(_ index: Int, of items: [Range<Int>], in container: Range<Int>, from bytes: inout [UInt8]) {
        if items.count == 1 {
            bytes.removeSubrange((container.lowerBound + 1)..<(container.upperBound - 1))
        } else if index > 0 {
            bytes.removeSubrange(items[index - 1].upperBound..<items[index].upperBound)
        } else {
            bytes.removeSubrange(items[0].lowerBound..<items[1].lowerBound)
        }
    }

    // MARK: - Comprobar

    /// Todo lo que no es de Notchly, para comparar antes y después. Los eventos vacíos no cuentan.
    private static func others(in root: [String: Any]) -> [String: Any] {
        var root = root
        let hooks = (root["hooks"] as? [String: Any] ?? [:]).compactMapValues { value -> Any? in
            guard let items = value as? [[String: Any]] else { return value }
            let kept = items.compactMap { item -> [String: Any]? in
                guard let handlers = item["hooks"] as? [[String: Any]] else { return role(of: item) == nil ? item : nil }
                let rest = handlers.filter { role(of: $0) == nil }
                if rest.isEmpty, !handlers.isEmpty { return nil }
                var item = item
                item["hooks"] = rest
                return item
            }
            return kept.isEmpty ? nil : kept
        }
        root["hooks"] = hooks.isEmpty ? nil : hooks
        return root
    }
}
