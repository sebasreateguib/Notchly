import Foundation
import SwiftUI

/// Un evento de un agente, tal como lo mandan los hooks de Claude Code por stdin
/// (https://docs.claude.com/en/docs/claude-code/hooks). El helper de Notchly lo reenvía sin cambios
/// por el socket, y le agrega `notchly_agent` para saber de qué agente viene.
///
/// Los de Cursor (https://cursor.com/docs/agent/hooks) se traducen aquí mismo a los de Claude Code,
/// así el resto de Notchly no distingue entre los dos (ver `CursorHooks`).
///
/// Copilot CLI (hooks en `~/.copilot/hooks/`, con los nombres en PascalCase) manda los mismos nombres y
/// campos que Claude Code, pero con sus propias herramientas (ver `CopilotHooks`).
///
/// El CLI de Cursor sobre el agente de Grok (hooks en `~/.grok/hooks/`) ya manda los nombres de
/// Claude Code, pero con sus propias herramientas y algunos eventos de más (ver `isFromGrok`).
struct AgentEvent: Decodable, Sendable {
    let sessionID: String
    let hookEventName: String
    let cwd: String?
    let transcriptPath: String?
    let toolName: String?
    let toolCallID: String?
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
    /// Claude Code: el evento viene de un subagente (la herramienta `Agent`), no de tu sesión. Llega con el
    /// `session_id` de la sesión que lo lanzó; esto dice cuál de sus subagentes es. También en
    /// `SubagentStart` y `SubagentStop`.
    let subagentID: String?
    /// El tipo de ese subagente (`general-purpose`, `Explore`…).
    let subagentKind: String?

    enum CodingKeys: String, CodingKey {
        case sessionID = "session_id"
        case hookEventName = "hook_event_name"
        case cwd
        case transcriptPath = "transcript_path"
        case toolCallID = "tool_call_id"
        case toolName = "tool_name"
        case toolInput = "tool_input"
        case toolResponse = "tool_response"
        case toolResult = "tool_result"  // Copilot CLI
        case camelSessionID = "sessionId"  // Copilot CLI: el evento `PermissionRequest` no está bien documentado
        case camelToolName = "toolName"
        case camelToolInput = "toolInput"
        case camelToolArgs = "toolArgs"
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
        case command  // beforeShellExecution
        // Solo el agente de Grok.
        case grokEventName = "hookEventName"
        case reason
        case subagentType
        // Claude Code, dentro de un subagente.
        case subagentID = "agent_id"
        case subagentKind = "agent_type"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let event = try container.decode(String.self, forKey: .hookEventName)
        // Cursor: el id estable de la conversación es `conversation_id` (`session_id` solo viene al
        // empezar y al terminar, y es el mismo).
        let conversation = try? container.decodeIfPresent(String.self, forKey: .conversationID)
        sessionID = try (try? container.decodeIfPresent(String.self, forKey: .sessionID)) ?? conversation
            ?? (try? container.decodeIfPresent(String.self, forKey: .camelSessionID))
            ?? container.decode(String.self, forKey: .sessionID)
        subagentID = try? container.decodeIfPresent(String.self, forKey: .subagentID)
        subagentKind = try? container.decodeIfPresent(String.self, forKey: .subagentKind)
        let roots = try? container.decodeIfPresent([String].self, forKey: .workspaceRoots)
        cwd = (try? container.decodeIfPresent(String.self, forKey: .cwd)) ?? roots?.first
        transcriptPath = try? container.decodeIfPresent(String.self, forKey: .transcriptPath)
        toolCallID = try? container.decodeIfPresent(String.self, forKey: .toolCallID)
        let tool = try? container.decodeIfPresent(String.self, forKey: .toolName)
        var input = try? container.decodeIfPresent([String: JSONValue].self, forKey: .toolInput)
        toolResponse = (try? container.decodeIfPresent(JSONValue.self, forKey: .toolResponse))
            ?? (try? container.decodeIfPresent(JSONValue.self, forKey: .toolResult))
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

        if stamped == .copilot {
            // Copilot CLI: igual que Claude Code, con otras herramientas, y `tool_input` a veces como
            // texto JSON. Sus avisos (`Notification`) son más que preguntas: solo importan los
            // permisos y las preguntas.
            let type = try? container.decodeIfPresent(String.self, forKey: .notificationType)
            let isChatter = event == "Notification" && type != "permission_prompt" && type != "elicitation_dialog"
            hookEventName = isChatter ? Self.ignored : event
            agent = .copilot
            let copilotTool = tool ?? (try? container.decodeIfPresent(String.self, forKey: .camelToolName))
            toolName = copilotTool.map(CopilotHooks.claudeTool)
            let camelInput = try? container.decodeIfPresent([String: JSONValue].self, forKey: .camelToolInput)
            let camelArgs = try? container.decodeIfPresent([String: JSONValue].self, forKey: .camelToolArgs)
            let copilotInput = input ?? camelInput ?? camelArgs
                ?? CopilotHooks.arguments(in: container, key: .toolInput)
            toolInput = Self.normalized(QuestionShape.claudeLike(copilotInput) ?? copilotInput)
            lastAssistantMessage = lastMessage
            error = errorKind
            errorDetails = details
            return
        }

        if stamped == .codex {
            // Codex: los nombres y los campos de Claude Code (`PermissionRequest` incluido), con sus
            // propias herramientas (ver `CodexHooks`). Lo que no es de tu sesión se ignora.
            agent = .codex
            hookEventName = CodexHooks.ignoredEvents.contains(event) ? Self.ignored
                : (event == "Interrupt" ? "Interrupted" : event)
            toolName = tool.map(CodexHooks.claudeTool)
            let codexInput = input ?? CopilotHooks.arguments(in: container, key: .toolInput)
            toolInput = Self.normalized(CodexHooks.input(tool: tool, input: codexInput))
            lastAssistantMessage = lastMessage
            error = errorKind
            errorDetails = details
            return
        }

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
            // Su herramienta de preguntas (`ask_user_question`), con la forma de la de Claude Code.
            let isQuestion = toolName == "AskUserQuestion"
            toolInput = Self.normalized(isQuestion ? (QuestionShape.claudeLike(input) ?? input) : input)
            lastAssistantMessage = lastMessage
            error = errorKind
            errorDetails = details
            return
        }

        guard let cursorEvent = CursorHooks.claudeEvent(for: event) else {
            agent = fromCursor ? .cursor : stamped
            // Claude Code: `Interrupt` llega al detener la respuesta (esc, un permiso que negaste,
            // rewind). Sin él no llega `Stop` y la sesión parecería seguir trabajando.
            hookEventName = event == "Interrupt" ? "Interrupted" : event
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
        case "beforeShellExecution":
            // El permiso de un comando (ver `CursorHooks`): como el `PermissionRequest` de Claude Code.
            toolName = "Bash"
            var shell: [String: JSONValue] = [:]
            if let command = try? container.decodeIfPresent(String.self, forKey: .command) {
                shell["command"] = .string(command)
            }
            input = shell
        case "beforeMCPExecution":
            toolName = "mcp__MCP__" + (tool ?? "tool")
            input = input ?? CopilotHooks.arguments(in: container, key: .toolInput)
        case "preToolUse":
            // Solo llega el de la herramienta de preguntas (`notchly-hook cursor AskUserQuestion`).
            input = QuestionShape.claudeLike(input ?? CopilotHooks.arguments(in: container, key: .toolInput)) ?? input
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
        if fields["content"] == nil, let contents = fields["contents"] ?? fields["file_text"] {
            fields["content"] = contents
        }
        if fields["old_string"] == nil, let old = fields["old_str"] { fields["old_string"] = old }
        if fields["new_string"] == nil, let new = fields["new_str"] { fields["new_string"] = new }
        return fields
    }

    /// Un campo de texto de `tool_input` (`file_path`, `command`, `pattern`…).
    func input(_ key: String) -> String? {
        toolInput?[key]?.string
    }
}

/// Traducción de los hooks de Cursor (https://cursor.com/docs/agent/hooks) a los de Claude Code.
///
/// Los hooks que deciden (`beforeShellExecution`, `beforeMCPExecution`, `preToolUse`) bloquean la
/// acción si no contestan un JSON válido, así que solo se usan si los pones tú, y el helper siempre
/// contesta algo (ver tools/notchly-hook.c). Los pasos normales llegan cuando la herramienta ya
/// terminó (`postToolUse`).
///
/// Ojo: `beforeShellExecution` salta con CADA comando (Cursor no avisa solo de los que necesitan
/// permiso), así que con ese hook el notch te pregunta por todos.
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
        // Permisos y preguntas (opcionales, ver arriba).
        "beforeShellExecution": "PermissionRequest",
        "beforeMCPExecution": "PermissionRequest",
        "preToolUse": "PreToolUse",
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
        case "AskQuestion", "ask_question", "ask_user", "ask_user_question": "AskUserQuestion"
        case "MultiEdit", "StrReplace", "search_replace", "edit_file": "Edit"
        case "Search", "codebase_search": "Grep"
        case "LS", "list_dir": "LS"
        case "Glob", "glob_file_search", "file_search": "Glob"
        default: tool
        }
    }
}

/// La herramienta de preguntas de Codex (`request_user_input`), Cursor (`AskQuestion`) y Copilot
/// (`ask_user`) con la forma de la de Claude Code (`questions` → opciones), que es la que sabe mostrar
/// Notchly. Cada una la llama distinto (`question`/`prompt`, `options`/`choices`, opciones como texto o
/// como objetos con `label`); si no se entiende, `nil` y se pregunta en la terminal como siempre.
enum QuestionShape {
    static func claudeLike(_ input: [String: JSONValue]?) -> [String: JSONValue]? {
        guard let input else { return nil }
        if let form = elicitation(input) { return form }
        let raw: [JSONValue]
        if let questions = input["questions"]?.array {
            raw = questions
        } else if input["question"] != nil || input["prompt"] != nil {
            raw = [.object(input)]
        } else {
            return nil
        }
        let items = raw.compactMap { item -> JSONValue? in
            guard let text = (item["question"] ?? item["prompt"] ?? item["text"])?.string, !text.isEmpty
            else { return nil }
            let list = (item["options"] ?? item["choices"])?.array ?? []
            let options = list.compactMap { option -> JSONValue? in
                if let label = option.string { return .object(["label": .string(label)]) }
                guard let label = (option["label"] ?? option["title"] ?? option["text"])?.string else { return nil }
                var fields: [String: JSONValue] = ["label": .string(label)]
                if let description = option["description"] { fields["description"] = description }
                return .object(fields)
            }
            var multiple = false
            for key in ["multiSelect", "allow_multiple", "multiple"] {
                if case .bool(true) = item[key] ?? .null { multiple = true }
            }
            var question: [String: JSONValue] = [
                "question": .string(text),
                "multiSelect": .bool(multiple),
                "options": .array(options),
            ]
            if let header = (item["header"] ?? item["title"])?.string, !header.isEmpty {
                question["header"] = .string(header)
            }
            return .object(question)
        }
        guard !items.isEmpty, items.count == raw.count else { return nil }
        return ["questions": .array(items)]
    }
}

extension QuestionShape {
    /// El `ask_user` de Copilot es un formulario: `message` y `requestedSchema.properties`, un campo por
    /// pregunta (`oneOf`/`enum` con las opciones, `boolean`, o texto libre sin opciones).
    static func elicitation(_ input: [String: JSONValue]) -> [String: JSONValue]? {
        guard let message = input["message"]?.string, let schema = input["requestedSchema"],
              case .object(let fields)? = schema["properties"], !fields.isEmpty else { return nil }
        let keys = fields.keys.sorted()
        let items: [JSONValue] = keys.compactMap { key in
            guard let spec = fields[key] else { return nil }
            let title = spec["title"]?.string ?? key
            var labels: [String] = []
            var multiple = false
            var choices = spec["oneOf"]?.array ?? spec["enum"]?.array
            if choices == nil, spec["type"]?.string == "array" {
                // Varias a la vez: las opciones están en `items`.
                choices = spec["items"]?["anyOf"]?.array ?? spec["items"]?["oneOf"]?.array ?? spec["items"]?["enum"]?.array
                multiple = true
            }
            for choice in choices ?? [] {
                if let text = choice.string { labels.append(text) }
                else if let text = (choice["title"] ?? choice["const"])?.string { labels.append(text) }
            }
            if labels.isEmpty, spec["type"]?.string == "boolean" { labels = ["Yes", "No"] }
            // Con un solo campo, la pregunta es el mensaje; con varios, cada una lleva su título.
            let text = keys.count == 1 ? message : "\(message) — \(title)"
            let options = labels.map { JSONValue.object(["label": .string($0)]) }
            return .object(["question": .string(text), "header": .string(title),
                            "multiSelect": .bool(multiple), "options": .array(options)])
        }
        guard items.count == keys.count else { return nil }
        return ["questions": .array(items)]
    }
}

/// Codex (https://developers.openai.com/codex/hooks): los eventos y campos de Claude Code, con
/// `PermissionRequest` (se contesta igual) y su propia lista de herramientas.
enum CodexHooks {
    /// Lo que no es de tu sesión o no cambia nada en el notch.
    static let ignoredEvents: Set<String> = [
        "SubagentStart", "SubagentStop", "PreModelRequest", "PostModelRequest", "PreCompact", "PostCompact",
    ]

    static func claudeTool(_ tool: String) -> String {
        switch tool {
        case "exec_command", "shell", "local_shell", "container.exec": "Bash"
        case "apply_patch": "Edit"
        case "request_user_input": "AskUserQuestion"
        case "update_plan": "TodoWrite"
        case "spawn_agent": "Task"
        case "view_image": "Read"
        default: tool
        }
    }

    /// `apply_patch` trae el parche entero (`*** Update File: ruta`, con líneas `+` y `-`): se saca el
    /// archivo y lo que cambia, como un Edit de Claude Code. `exec_command` usa `cmd`.
    static func input(tool: String?, input: [String: JSONValue]?) -> [String: JSONValue]? {
        var fields = input ?? [:]
        switch tool {
        case "exec_command":
            if fields["command"] == nil, let cmd = fields["cmd"] { fields["command"] = cmd }
        case "apply_patch":
            let patch = (fields["command"] ?? fields["input"] ?? fields["patch"])?.string ?? ""
            var added: [String] = [], removed: [String] = []
            for line in patch.split(separator: "\n", omittingEmptySubsequences: false) {
                if line.hasPrefix("*** Add File: ") || line.hasPrefix("*** Update File: ")
                    || line.hasPrefix("*** Delete File: ") {
                    if fields["file_path"] == nil {
                        let name = line.drop { $0 != ":" }.dropFirst().trimmingCharacters(in: .whitespaces)
                        fields["file_path"] = .string(name)
                    }
                } else if line.hasPrefix("+"), !line.hasPrefix("+++") {
                    added.append(String(line.dropFirst()))
                } else if line.hasPrefix("-"), !line.hasPrefix("---") {
                    removed.append(String(line.dropFirst()))
                }
            }
            fields["new_string"] = .string(added.joined(separator: "\n"))
            fields["old_string"] = .string(removed.joined(separator: "\n"))
        case "request_user_input":
            return QuestionShape.claudeLike(fields) ?? fields
        default:
            break
        }
        return fields.isEmpty && input == nil ? nil : fields
    }
}

/// Copilot CLI (https://docs.github.com/en/copilot/reference/copilot-cli-reference/cli-hooks-reference).
///
/// Con los eventos en PascalCase (`SessionStart`, `PreToolUse`, `Stop`…) manda los mismos campos que
/// Claude Code (`session_id`, `tool_name`, `tool_input`…), así que casi no hay que traducir. `PreToolUse`
/// no se usa para decidir (su respuesta deja o bloquea la herramienta): Notchly solo mira. Los permisos
/// sí se contestan desde el notch, con `PermissionRequest` (ver AgentPermission).
enum CopilotHooks {
    /// Las herramientas de Copilot con el nombre que usa Claude Code (para el título y el estado).
    /// Los nombres de Claude Code se dejan como llegan.
    static func claudeTool(_ tool: String) -> String {
        switch tool {
        case "bash", "powershell", "read_bash", "write_bash", "stop_bash", "shell": "Bash"
        case "view", "read", "read_file": "Read"
        case "edit", "str_replace", "str_replace_editor": "Edit"
        case "create", "write", "create_file": "Write"
        case "grep", "search": "Grep"
        case "glob", "find": "Glob"
        case "ls", "list_dir": "LS"
        case "web_fetch": "WebFetch"
        case "web_search": "WebSearch"
        case "task", "subagent": "Task"
        case "ask_user": "AskUserQuestion"
        default: tool
        }
    }

    /// `tool_input` que llega como texto JSON (`"{\"command\":\"ls\"}"`) en vez de como objeto.
    static func arguments<Key: CodingKey>(in container: KeyedDecodingContainer<Key>, key: Key) -> [String: JSONValue]? {
        guard let text = try? container.decodeIfPresent(String.self, forKey: key),
              let data = text.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode([String: JSONValue].self, from: data)
    }
}

/// Los agentes que Notchly reconoce. El helper de cada uno manda su nombre en `notchly_agent`
/// (Claude Code por defecto). El icono de cada uno sale de `assets/<rawValue>.svg` (AgentIconLibrary).
enum AgentKind: String, Codable, Sendable, CaseIterable {
    case claude
    case codex
    case cursor
    case copilot
    case omp
    case opencode
    case antigravity

    var displayName: String {
        switch self {
        case .claude: "Claude"
        case .codex: "Codex"
        case .cursor: "Cursor"
        case .copilot: "Copilot"
        case .omp: "OMP"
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
        case .omp: Color(red: 0.65, green: 0.37, blue: 0.93)  // el violeta del medio de su logo
        case .copilot: Color(red: 0.72, green: 0.55, blue: 1)
        case .antigravity: Color(red: 0.45, green: 0.65, blue: 1)
        }
    }

    /// Los colores de su luz en Build mode, si su logo tiene varios; `nil`: los tonos de `color`
    /// (ver `LightFlow.tones`). El de OMP va de rosa a violeta, azul y celeste, y vuelve por los mismos
    /// para que el primero y el último sean iguales y la luz fluya sin cortes.
    var lightPalette: [Color]? {
        guard self == .omp else { return nil }
        let pink = Color(red: 0.973, green: 0.31, blue: 0.8)      // #F84FCC
        let violet = Color(red: 0.616, green: 0.376, blue: 0.941) // #9D60F0
        let blue = Color(red: 0.357, green: 0.569, blue: 0.933)   // #5B91EE
        let cyan = Color(red: 0.161, green: 0.729, blue: 0.91)    // #29BAE8
        return [pink, violet, blue, cyan, blue, violet, pink]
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
