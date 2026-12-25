import Foundation

/// Conecta (o desconecta) los agentes con Notchly desde Ajustes → Agents, para no tener que editar sus
/// archivos a mano. A Claude Code, Codex, Cursor y Copilot les agrega sus hooks (ver `HookFile`); a
/// OpenCode y OMP les copia la extensión que viene dentro de la app.
///
/// Solo corre cuando aprietas el botón. Antes de tocar un archivo que ya existe guarda una copia al lado
/// (`….notchly-hooks-backup`).
struct AgentConnector {
    enum Status: Equatable {
        case notInstalled
        case notConnected
        case outdated     // le falta algún evento, o la extensión es de otra versión
        case connected
        case unreadable(String)
    }

    static let supported: [AgentKind] = [.claude, .codex, .cursor, .copilot, .opencode, .omp]

    var home = FileManager.default.homeDirectoryForCurrentUser
    var helper = AgentHookInstaller.helperURL.path
    var extensions = Bundle.main.resourceURL?.appendingPathComponent("assets")

    private var files: FileManager { .default }

    // MARK: - Qué va en cada agente

    private struct Target {
        let path: String
        let entries: [HookFile.Entry]
        /// Cómo empieza el archivo si todavía no existe.
        var template = "{}\n"
    }

    /// La carpeta que deja cada agente al instalarse.
    private func folder(of agent: AgentKind) -> String? {
        switch agent {
        case .claude: ".claude"
        case .codex: ".codex"
        case .cursor: ".cursor"
        case .copilot: ".copilot"
        case .opencode: ".config/opencode"
        case .omp: ".omp"
        case .antigravity: nil
        }
    }

    private func exists(_ path: String) -> Bool { files.fileExists(atPath: home.appendingPathComponent(path).path) }

    private func targets(for agent: AgentKind) -> [Target] {
        let versioned = "{\n  \"version\": 1\n}\n"
        switch agent {
        case .claude:
            let events = ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "PostToolUseFailure", "Notification",
                          "Stop", "StopFailure", "Interrupt", "SubagentStart", "SubagentStop", "SessionEnd"]
            return [Target(path: ".claude/settings.json", entries:
                events.map { grouped($0, "claude", [("async", .bool(true))]) } + [
                    grouped("PermissionRequest", "claude PermissionRequest", [("timeout", .number(300))]),
                    grouped("PreToolUse", "claude AskUserQuestion", matcher: "AskUserQuestion", [("timeout", .number(130))]),
                ])]
        case .codex:
            let events = ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "Stop", "SessionEnd", "Interrupt"]
            return [Target(path: ".codex/hooks.json", entries:
                events.map { grouped($0, "codex", [("timeout", .number(5))]) } + [
                    grouped("PermissionRequest", "codex PermissionRequest", [("timeout", .number(300))]),
                    grouped("PreToolUse", "codex AskUserQuestion", matcher: "^request_user_input$", [("timeout", .number(130))]),
                ])]
        case .cursor:
            // Sin los hooks de permisos: Cursor los corre con todos los comandos, no solo con los que piden permiso.
            let events = ["sessionStart", "sessionEnd", "beforeSubmitPrompt", "postToolUse", "postToolUseFailure",
                          "afterFileEdit", "afterAgentResponse", "stop"]
            var targets = [Target(path: ".cursor/hooks.json", entries: events.map { event in
                HookFile.Entry(event: event, role: "cursor \(event)", json: .object([
                    ("command", .text(command("cursor \(event)"))), ("timeout", .number(5)),
                ]))
            }, template: versioned)]
            // La CLI nueva de Cursor corre sobre el agente de Grok, que lee sus propios hooks.
            if exists(".grok") {
                let events = ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "PostToolUseFailure", "Stop",
                              "StopFailure", "StopCancelled", "SessionEnd"]
                targets.append(Target(path: ".grok/hooks/notchly.json", entries:
                    events.map { direct($0, ["cursor"], timeout: 5) } + [
                        direct("Notification", ["cursor"], matcher: "permission_prompt", timeout: 5),
                        direct("PreToolUse", ["cursor", "AskUserQuestion"], matcher: "ask_user_question", timeout: 130),
                    ]))
            }
            return targets
        case .copilot:
            func entry(_ event: String, _ args: [String], _ timeout: Int) -> HookFile.Entry {
                HookFile.Entry(event: event, role: args.joined(separator: " "), json: .object([
                    ("type", .text("command")), ("exec", .text(helper)), ("args", .list(args.map { .text($0) })),
                    ("timeoutSec", .number(timeout)),
                ]))
            }
            let events = ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "PostToolUseFailure", "Stop",
                          "SessionEnd", "Notification"]
            return [Target(path: ".copilot/hooks/notchly.json", entries: events.map { entry($0, ["copilot"], 5) } + [
                entry("PreToolUse", ["copilot", "AskUserQuestion"], 130),
                entry("PermissionRequest", ["copilot", "PermissionRequest"], 300),
            ], template: versioned)]
        case .opencode, .omp, .antigravity:
            return []
        }
    }

    /// El helper entre comillas (su ruta tiene un espacio), como lo ejecuta un shell.
    private func command(_ role: String) -> String { "\"\(helper)\" \(role)" }

    private func group(_ matcher: String?, _ handler: [(String, HookFile.JSONText)]) -> HookFile.JSONText {
        .object((matcher.map { [("matcher", .text($0))] } ?? []) + [("hooks", .list([.object(handler)]))])
    }

    /// Un hook de Claude Code o Codex.
    private func grouped(_ event: String, _ role: String, matcher: String? = nil,
                         _ options: [(String, HookFile.JSONText)]) -> HookFile.Entry {
        HookFile.Entry(event: event, role: role, json: group(matcher, [
            ("type", .text("command")), ("command", .text(command(role))),
        ] + options))
    }

    /// Un hook de Grok: corre el helper sin shell, con los argumentos aparte.
    private func direct(_ event: String, _ args: [String], matcher: String? = nil, timeout: Int) -> HookFile.Entry {
        HookFile.Entry(event: event, role: args.joined(separator: " "), json: group(matcher, [
            ("type", .text("command")), ("command", .text(helper)), ("args", .list(args.map { .text($0) })),
            ("timeout", .number(timeout)),
        ]))
    }

    /// La extensión de OpenCode u OMP: la que viene en la app y dónde va.
    private func plugin(for agent: AgentKind) -> (source: URL, destination: URL)? {
        guard let extensions else { return nil }
        switch agent {
        case .opencode:
            return (extensions.appendingPathComponent("notchly-opencode.js"),
                    home.appendingPathComponent(".config/opencode/plugins/notchly-opencode.js"))
        case .omp:
            return (extensions.appendingPathComponent("notchly-omp.ts"),
                    home.appendingPathComponent(".omp/agent/extensions/notchly-omp.ts"))
        default: return nil
        }
    }

    // MARK: - Estado

    func status(of agent: AgentKind) -> Status {
        guard let folder = folder(of: agent), exists(folder) else { return .notInstalled }
        if let plugin = plugin(for: agent) {
            guard files.fileExists(atPath: plugin.destination.path) else { return .notConnected }
            return files.contentsEqual(atPath: plugin.source.path, andPath: plugin.destination.path) ? .connected : .outdated
        }
        var found = 0, expected = 0
        for target in targets(for: agent) {
            expected += target.entries.count
            let url = home.appendingPathComponent(target.path)
            guard files.fileExists(atPath: url.path) else { continue }
            guard let data = try? Data(contentsOf: url), let present = HookFile.installed(in: data) else {
                return .unreadable(target.path)
            }
            found += target.entries.filter { present.contains("\($0.event)|\($0.role)") }.count
        }
        return found == 0 ? .notConnected : found == expected ? .connected : .outdated
    }

    // MARK: - Conectar y desconectar

    func connect(_ agent: AgentKind) throws {
        if let plugin = plugin(for: agent) {
            let data = try Data(contentsOf: plugin.source)
            try files.createDirectory(at: plugin.destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try write(data, to: plugin.destination)
            return
        }
        // Primero se calculan todos los cambios: si uno falla, no se escribe ninguno.
        let changes = try targets(for: agent).map { target in
            let url = home.appendingPathComponent(target.path)
            let original = files.fileExists(atPath: url.path) ? try Data(contentsOf: url) : nil
            return (url, original, try HookFile.adding(target.entries, to: original ?? Data(target.template.utf8)))
        }
        for (url, original, result) in changes where original != result {
            if let original {
                // La copia es de antes de conectar: al actualizar unos hooks que ya estaban, se queda la que había.
                if HookFile.installed(in: original)?.isEmpty == true { try backUp(url) }
            } else {
                try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            }
            try write(result, to: url)
        }
    }

    func disconnect(_ agent: AgentKind) throws {
        if let plugin = plugin(for: agent) {
            guard files.fileExists(atPath: plugin.destination.path) else { return }
            // Si no es la nuestra tal cual (otra versión, o la cambiaste), va a la Papelera.
            if files.contentsEqual(atPath: plugin.source.path, andPath: plugin.destination.path) {
                try files.removeItem(at: plugin.destination)
            } else {
                try files.trashItem(at: plugin.destination, resultingItemURL: nil)
            }
            return
        }
        let changes = try targets(for: agent).compactMap { target -> (URL, Data, Data)? in
            let url = home.appendingPathComponent(target.path)
            guard files.fileExists(atPath: url.path) else { return nil }
            let original = try Data(contentsOf: url)
            return (url, original, try HookFile.removing(from: original))
        }
        for (url, original, result) in changes where original != result {
            // `notchly.json` es solo nuestro: si quedó sin nada, se borra.
            if url.lastPathComponent == "notchly.json", isEmpty(result) {
                try files.removeItem(at: url)
            } else {
                try write(result, to: url)
            }
        }
    }

    private func isEmpty(_ data: Data) -> Bool {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return false }
        return (root["hooks"] as? [String: Any] ?? [:]).isEmpty && root.keys.allSatisfy { $0 == "hooks" || $0 == "version" }
    }

    // MARK: - Escribir

    /// Si el archivo es un enlace (dotfiles), se escribe en el de verdad. Conserva sus permisos.
    private func write(_ data: Data, to url: URL) throws {
        let real = url.resolvingSymlinksInPath()
        let permissions = try? files.attributesOfItem(atPath: real.path)[.posixPermissions]
        try data.write(to: real, options: .atomic)
        if let permissions { try files.setAttributes([.posixPermissions: permissions], ofItemAtPath: real.path) }
    }

    private func backUp(_ url: URL) throws {
        let backup = url.appendingPathExtension("notchly-hooks-backup")
        if files.fileExists(atPath: backup.path) { try files.removeItem(at: backup) }
        try files.copyItem(at: url.resolvingSymlinksInPath(), to: backup)
    }
}
