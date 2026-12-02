import Foundation
import SwiftUI

/// Un evento de un agente, tal como lo mandan los hooks de Claude Code por stdin
/// (https://docs.claude.com/en/docs/claude-code/hooks). El helper de Notchly lo reenvía sin cambios
/// por el socket, y le agrega `notchly_agent` para saber de qué agente viene.
///
/// Los de Cursor (https://cursor.com/docs/agent/hooks) se traducen aquí mismo a los de Claude Code,
/// así el resto de Notchly no distingue entre los dos (ver `CursorHooks`).
///
/// El CLI de Cursor sobre el agente de Grok (hooks en `~/.grok/hooks/`) ya manda los nombres de
/// Claude Code, pero con sus propias herramientas y algunos eventos de más (ver `isFromGrok`).
struct AgentEvent: Decodable, Sendable {
    let sessionID: String
    let hookEventName: String
    let cwd: String?
    let transcriptPath: String?
    let toolName: String?
    let toolInput: [String: JSONValue]?
    let toolResponse: JSONValue?
    /// `UserPromptSubmit`: lo que le escribiste.
    let prompt: String?
    /// `Notification`: el aviso (por ejemplo, que necesita permiso o que espera tu respuesta).
    let message: String?
    /// `Notification`: `permission_prompt`, `idle_prompt`, `elicitation_dialog`…
    let notificationType: String?
    /// `Stop` / `StopFailure`: el texto del último mensaje del agente (Claude Code lo corta a ~1000 caracteres).
    let lastAssistantMessage: String?
    /// `StopFailure`: qué falló (`rate_limit`, `authentication_failed`…) y el detalle.
    let error: String?
    let errorDetails: String?
    /// `PermissionRequest`: las reglas que Claude Code sugiere para "permitir siempre". Se devuelven
    /// tal cual si eliges esa opción.
    let permissionSuggestions: JSONValue?
    /// Claude Code: el modo de permisos de la sesión (`default`, `plan`, `acceptEdits`, `bypassPermissions`).
    let permissionMode: String?
    /// Llegó por `notchly-hook claude AskUserQuestion`: el `PreToolUse` de una pregunta, con el helper
    /// esperando tu respuesta (ver AgentQuestion).
    let asksQuestion: Bool
    let agent: AgentKind

    enum CodingKeys: String, CodingKey {
        case sessionID = "session_id"
        case hookEventName = "hook_event_name"
        case cwd
        case transcriptPath = "transcript_path"
        case toolName = "tool_name"
        case toolInput = "tool_input"
        case toolResponse = "tool_response"
        case prompt
        case message
        case notificationType = "notification_type"
        case lastAssistantMessage = "last_assistant_message"
        case error
        case errorDetails = "error_details"
        case permissionSuggestions = "permission_suggestions"
        case permissionMode = "permission_mode"
        case agent = "notchly_agent"
        case asksQuestion = "notchly_question"
        // Solo Cursor.
        case cursorVersion = "cursor_version"
        case conversationID = "conversation_id"
        case workspaceRoots = "workspace_roots"
        case status
        case text
        case filePath = "file_path"
        case edits
        case errorMessage = "error_message"
        // Solo el agente de Grok.
        case grokEventName = "hookEventName"
        case reason
        case subagentType
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let event = try container.decode(String.self, forKey: .hookEventName)
        // Cursor: el id estable de la conversación es `conversation_id` (`session_id` solo viene al
        // empezar y al terminar, y es el mismo).
        let conversation = try? container.decodeIfPresent(String.self, forKey: .conversationID)
        sessionID = try (try? container.decodeIfPresent(String.self, forKey: .sessionID)) ?? conversation
            ?? container.decode(String.self, forKey: .sessionID)
        let roots = try? container.decodeIfPresent([String].self, forKey: .workspaceRoots)
        cwd = (try? container.decodeIfPresent(String.self, forKey: .cwd)) ?? roots?.first
        transcriptPath = try? container.decodeIfPresent(String.self, forKey: .transcriptPath)
        let tool = try? container.decodeIfPresent(String.self, forKey: .toolName)
        var input = try? container.decodeIfPresent([String: JSONValue].self, forKey: .toolInput)
        toolResponse = try? container.decodeIfPresent(JSONValue.self, forKey: .toolResponse)
        prompt = try? container.decodeIfPresent(String.self, forKey: .prompt)
        message = try? container.decodeIfPresent(String.self, forKey: .message)
        notificationType = try? container.decodeIfPresent(String.self, forKey: .notificationType)
        var lastMessage = try? container.decodeIfPresent(String.self, forKey: .lastAssistantMessage)
        var errorKind = try? container.decodeIfPresent(String.self, forKey: .error)
        var details = try? container.decodeIfPresent(String.self, forKey: .errorDetails)
        // Cursor también corre los hooks de Claude Code, que llaman `notchly-hook claude`.
        // El payload igual es de Cursor (`cursor_version`, `sessionStart`, `postToolUse`…): el icono
        // tiene que ser el de Cursor, no el que estampó el helper.
        let stamped = (try? container.decodeIfPresent(AgentKind.self, forKey: .agent)) ?? .claude
        let fromCursor = (try? container.decodeIfPresent(String.self, forKey: .cursorVersion)) != nil
            || CursorHooks.claudeEvent(for: event) != nil
        permissionSuggestions = try? container.decodeIfPresent(JSONValue.self, forKey: .permissionSuggestions)
        permissionMode = try? container.decodeIfPresent(String.self, forKey: .permissionMode)
        asksQuestion = (try? container.decodeIfPresent(Bool.self, forKey: .asksQuestion)) ?? false

        if container.contains(.grokEventName) {
            let reason = try? container.decodeIfPresent(String.self, forKey: .reason)
            let isSubagent = (try? container.decodeIfPresent(String.self, forKey: .subagentType)) != nil
            // Un subagente no es tu sesión, y al cerrar la sesión llega un `Stop` de más que no es
            // el final de una tarea.
            let isExtraStop = event == "Stop" && reason != nil && reason != "end_turn"
            if isSubagent || isExtraStop {
                hookEventName = Self.ignored
            } else {
                hookEventName = event == "StopCancelled" ? "Interrupted" : event
            }
            agent = stamped
            toolName = tool.map(CursorHooks.claudeTool)
            toolInput = Self.normalized(input)
            lastAssistantMessage = lastMessage
            error = errorKind
            errorDetails = details
            return
        }

        guard let cursorEvent = CursorHooks.claudeEvent(for: event) else {
            agent = fromCursor ? .cursor : stamped
            hookEventName = event
            toolName = tool
            toolInput = input
            lastAssistantMessage = lastMessage
            error = errorKind
            errorDetails = details
            return
        }

        agent = .cursor
        // Cursor → Claude Code.
        var name = cursorEvent
        var toolName = tool.map(CursorHooks.claudeTool)
        switch event {
        case "stop":
            let status = try? container.decodeIfPresent(String.self, forKey: .status)
            if status == "error" {
                name = "StopFailure"
                errorKind = "unknown"
            } else if status == "aborted" {
                name = "Interrupted"
            }
        case "afterAgentResponse":
            lastMessage = try? container.decodeIfPresent(String.self, forKey: .text)
        case "afterFileEdit":
            // Como un MultiEdit de Claude Code: el archivo y sus cambios.
            toolName = "MultiEdit"
            var fileInput: [String: JSONValue] = [:]
            if let path = try? container.decodeIfPresent(String.self, forKey: .filePath) {
                fileInput["file_path"] = .string(path)
            }
            if let edits = try? container.decodeIfPresent(JSONValue.self, forKey: .edits) {
                fileInput["edits"] = edits
            }
            input = fileInput
        case "postToolUseFailure":
            details = try? container.decodeIfPresent(String.self, forKey: .errorMessage)
        default:
            break
        }
        hookEventName = name
        self.toolName = toolName
        toolInput = Self.normalized(input)
        lastAssistantMessage = lastMessage
        error = errorKind
        errorDetails = details
    }

    /// Un evento que llega pero no cambia nada en el notch.
    static let ignored = "Ignored"

    /// El archivo y su contenido pueden venir con otro nombre: se dejan también como en Claude Code.
    private static func normalized(_ input: [String: JSONValue]?) -> [String: JSONValue]? {
        guard var fields = input else { return nil }
        if fields["file_path"] == nil, let path = fields["path"] ?? fields["target_file"] ?? fields["file"] {
            fields["file_path"] = path
        }
        if fields["content"] == nil, let contents = fields["contents"] {
            fields["content"] = contents
        }
        return fields
    }

    /// Un campo de texto de `tool_input` (`file_path`, `command`, `pattern`…).
    func input(_ key: String) -> String? {
        toolInput?[key]?.string
    }
}

/// Traducción de los hooks de Cursor (https://cursor.com/docs/agent/hooks) a los de Claude Code.
///
/// No se usan los hooks de permisos de Cursor (`preToolUse`, `beforeShellExecution`…): si no
/// contestan un JSON válido, Cursor bloquea la acción, y Notchly solo mira. Por eso los pasos de
/// Cursor llegan cuando la herramienta ya terminó (`postToolUse`).
enum CursorHooks {
    /// Los eventos que Notchly escucha, con su equivalente en Claude Code. `Interrupted` (detenido
    /// a mano) y `AgentResponse` (el último mensaje, que llega justo antes de `stop`) no existen en
    /// Claude Code.
    static let events: [String: String] = [
        "sessionStart": "SessionStart",
        "sessionEnd": "SessionEnd",
        "beforeSubmitPrompt": "UserPromptSubmit",
        "postToolUse": "PostToolUse",
        "postToolUseFailure": "PostToolUseFailure",
        "afterFileEdit": "FileEdit",
        "afterAgentResponse": "AgentResponse",
        "stop": "Stop",
    ]

    static func claudeEvent(for cursorEvent: String) -> String? {
        events[cursorEvent]
    }

    /// Las herramientas de Cursor con el nombre que usa Claude Code (para el título y el estado).
    static func claudeTool(_ tool: String) -> String {
        switch tool {
        case "Shell", "run_terminal_command": "Bash"
        case "Delete": "Delete"
        case "read_file": "Read"
        case "write": "Write"
        case "hashline_edit": "Edit"
        case "grep": "Grep"
        case "web_search": "WebSearch"
        case "web_fetch": "WebFetch"
        case "spawn_subagent": "Task"
        case "MultiEdit", "StrReplace", "search_replace", "edit_file": "Edit"
        case "Search", "codebase_search": "Grep"
        case "LS", "list_dir": "LS"
        case "Glob", "glob_file_search", "file_search": "Glob"
        default: tool
        }
    }
}

/// Los agentes que Notchly reconoce. El helper de cada uno manda su nombre en `notchly_agent`
/// (Claude Code por defecto). El icono de cada uno sale de `assets/<rawValue>.svg` (AgentIconLibrary).
enum AgentKind: String, Codable, Sendable, CaseIterable {
    case claude
    case codex
    case cursor
    case opencode
    case antigravity

    var displayName: String {
        switch self {
        case .claude: "Claude"
        case .codex: "Codex"
        case .cursor: "Cursor"
        case .opencode: "OpenCode"
        case .antigravity: "Antigravity"
        }
    }

    /// Color de acento: los puntos de las alas, el paso en curso y el archivo actual.
    var color: Color {
        switch self {
        case .claude: AgentSession.claudeOrange
        case .codex: Color(red: 0.48, green: 0.62, blue: 1)
        case .cursor, .opencode: Color(white: 0.92)
        case .antigravity: Color(red: 0.45, green: 0.65, blue: 1)
        }
    }

    /// El color de la explosión al terminar. El de Claude es más vivo que su color de acento: ese
    /// terracota se apaga al sumarse la luz sobre la pantalla. Las demás luces usan `color`.
    var burstColor: Color {
        switch self {
        case .claude: Color(red: 1, green: 0.45, blue: 0.14)
        default: color
        }
    }

    /// Logos de un solo color oscuro: sobre el notch negro serían invisibles, se pintan de blanco.
    var hasMonochromeIcon: Bool {
        switch self {
        case .opencode: true
        default: false
        }
    }
}

/// JSON cualquiera (`tool_input` cambia según la herramienta).
enum JSONValue: Codable, Sendable, Equatable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case object([String: JSONValue])
    case array([JSONValue])
    case null

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() { self = .null }
        else if let value = try? container.decode(Bool.self) { self = .bool(value) }
        else if let value = try? container.decode(Double.self) { self = .number(value) }
        else if let value = try? container.decode(String.self) { self = .string(value) }
        else if let value = try? container.decode([JSONValue].self) { self = .array(value) }
        else { self = .object(try container.decode([String: JSONValue].self)) }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .bool(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .null: try container.encodeNil()
        }
    }

    var string: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    var array: [JSONValue]? {
        if case .array(let value) = self { return value }
        return nil
    }

    subscript(key: String) -> JSONValue? {
        if case .object(let value) = self { return value[key] }
        return nil
    }
}
