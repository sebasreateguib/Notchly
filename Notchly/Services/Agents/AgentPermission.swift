import Foundation

/// Algo que el agente quiere hacer y necesita tu permiso (el hook `PermissionRequest` de Claude
/// Code). Se contesta desde el notch con `AgentSessionStore.answer`.
///
/// La respuesta va por el mismo socket al helper, que la imprime para Claude Code:
/// `{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow"}}}`.
/// "Terminal" no contesta nada: Claude Code pregunta en la terminal como siempre.
///
/// Copilot CLI tiene el mismo hook (`PermissionRequest`), pero contesta con un objeto plano:
/// `{"behavior":"allow"}` o `{"behavior":"deny","message":"…"}`. Sin salida, sigue su flujo normal.
/// No sugiere reglas, así que solo hay Allow y Deny.
///
/// Codex contesta igual que Claude Code. Cursor, con `{"permission":"allow"|"deny"}` (y `{}`, sin decisión, si no hay
/// respuesta, que lo imprime el helper).
struct AgentPermission: Identifiable, Sendable {
    enum Answer: Sendable {
        case allow
        /// Permite y agrega la regla que sugirió Claude Code (`permission_suggestions`).
        case allowAlways
        case deny
        /// No decide: pregunta en la terminal.
        case terminal
    }

    let id = UUID()
    let sessionID: String
    let agent: AgentKind
    let tool: String
    let input: [String: JSONValue]?
    /// "Run a command", "Edit NotchView.swift"…
    let title: String
    /// El comando, la ruta o el link.
    let detail: String
    let symbol: String
    /// La regla de "permitir siempre", en palabras (`Bash(npm test:*)`). `nil`: no hay sugerencia.
    let alwaysRule: String?
    private let suggestions: JSONValue?

    init(event: AgentEvent) {
        sessionID = event.sessionID
        agent = event.agent
        tool = event.toolName ?? "Tool"
        input = event.toolInput
        suggestions = event.permissionSuggestions
        (title, detail, symbol) = Self.describe(tool: tool, event: event)
        alwaysRule = Self.ruleLabel(event.permissionSuggestions)
    }

    /// Lo que el helper imprime para Claude Code. `nil`: nada (pregunta en la terminal).
    func response(_ answer: Answer) -> Data? {
        let decision: [String: Any]
        switch answer {
        case .allow:
            decision = ["behavior": "allow"]
        case .allowAlways:
            var allow: [String: Any] = ["behavior": "allow"]
            if let suggestions, let raw = try? JSONEncoder().encode(suggestions),
               let rules = try? JSONSerialization.jsonObject(with: raw) {
                allow["updatedPermissions"] = rules
            }
            decision = allow
        case .deny:
            decision = ["behavior": "deny", "message": "The user denied this from Notchly."]
        case .terminal:
            return nil
        }
        if agent == .copilot { return try? JSONSerialization.data(withJSONObject: decision) }
        if agent == .cursor {
            // Cursor: `{"permission":"allow"}` o `{"permission":"deny","user_message":…,"agent_message":…}`.
            let allowed = decision["behavior"] as? String == "allow"
            let output: [String: Any] = allowed ? ["permission": "allow"] : [
                "permission": "deny", "user_message": "Denied in Notchly",
                "agent_message": "The user denied this from Notchly.",
            ]
            return try? JSONSerialization.data(withJSONObject: output)
        }
        let output: [String: Any] = ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": decision]]
        return try? JSONSerialization.data(withJSONObject: output)
    }

    // MARK: - En palabras

    private static func describe(tool: String, event: AgentEvent) -> (String, String, String) {
        let path = event.input("file_path").map(abbreviate)
        let name = path.map { ($0 as NSString).lastPathComponent }
        switch tool {
        case "Bash":
            return ("Run a command", event.input("command") ?? "", "terminal")
        case "Edit", "MultiEdit":
            return ("Edit \(name ?? "a file")", path ?? "", "pencil")
        case "Write":
            return ("Write \(name ?? "a file")", path ?? "", "square.and.pencil")
        case "NotebookEdit":
            return ("Edit a notebook", event.input("notebook_path").map(abbreviate) ?? "", "pencil")
        case "Read":
            return ("Read \(name ?? "a file")", path ?? "", "doc.text")
        case "WebFetch":
            return ("Open a web page", event.input("url") ?? "", "globe")
        case "WebSearch":
            return ("Search the web", event.input("query") ?? "", "magnifyingglass")
        default:
            // Herramientas de MCP: mcp__servidor__herramienta.
            if tool.hasPrefix("mcp__") {
                let parts = tool.split(separator: "_", omittingEmptySubsequences: true)
                let server = parts.count > 1 ? String(parts[1]) : "MCP"
                let action = parts.count > 2 ? parts[2...].joined(separator: "_") : tool
                return ("Use \(action) (\(server))", compact(event.toolInput), "puzzlepiece.extension")
            }
            return ("Use \(tool)", compact(event.toolInput), "wrench.and.screwdriver")
        }
    }

    /// `/Users/ana/x` → `~/x`.
    private static func abbreviate(_ path: String) -> String {
        (path as NSString).abbreviatingWithTildeInPath
    }

    /// El `tool_input` en una línea, para las herramientas que no tienen un campo principal.
    private static func compact(_ input: [String: JSONValue]?) -> String {
        guard let input, let data = try? JSONEncoder().encode(input),
              let text = String(data: data, encoding: .utf8) else { return "" }
        return String(text.prefix(300))
    }

    /// `[{"type":"addRules","rules":[{"toolName":"Bash","ruleContent":"npm test:*"}],…}]` →
    /// `Bash(npm test:*)`.
    private static func ruleLabel(_ suggestions: JSONValue?) -> String? {
        guard let items = suggestions?.array, !items.isEmpty else { return nil }
        var labels: [String] = []
        for item in items {
            switch item["type"]?.string {
            case "addRules", "replaceRules":
                for rule in item["rules"]?.array ?? [] {
                    guard let tool = rule["toolName"]?.string else { continue }
                    let content = rule["ruleContent"]?.string
                    labels.append(content.map { "\(tool)(\($0))" } ?? tool)
                }
            case "setMode":
                if item["mode"]?.string == "acceptEdits" { labels.append("accept edits this session") }
            case "addDirectories":
                let directories = (item["directories"]?.array ?? []).compactMap(\.string).map(abbreviate)
                if !directories.isEmpty { labels.append("access to \(directories.joined(separator: ", "))") }
            default:
                break
            }
        }
        return labels.isEmpty ? "the suggested rule" : labels.joined(separator: ", ")
    }
}
