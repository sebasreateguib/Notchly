import Foundation
import os
import SwiftUI

/// Qué está haciendo el agente. Cada estado tiene su animación alrededor del logo (AgentGlyph).
enum AgentState: Equatable, Sendable {
    /// Abierto, esperando que le escribas.
    case idle
    case thinking
    case reading
    case editing
    case running
    /// Te pidió permiso o te hizo una pregunta.
    case waiting
    case done
    case error

    var label: String {
        switch self {
        case .idle: "Idle"
        case .thinking: "Thinking…"
        case .reading: "Reading…"
        case .editing: "Editing…"
        case .running: "Running…"
        case .waiting: "Needs your answer"
        case .done: "Done"
        case .error: "Error"
        }
    }

    /// Trabajando de verdad (no esperando ni terminado).
    var isWorking: Bool {
        switch self {
        case .thinking, .reading, .editing, .running: true
        default: false
        }
    }

    /// La tarea terminó, bien o mal.
    var isFinished: Bool {
        self == .done || self == .error
    }

    var tint: Color { tint(for: .claude) }

    /// Amarillo, verde o rojo para esperar, terminar o fallar; trabajando, el color del agente.
    func tint(for agent: AgentKind) -> Color {
        switch self {
        case .waiting: .yellow
        case .done: .green
        case .error: .red
        default: agent.color
        }
    }
}

/// Un paso del agente: una herramienta que usó (leer un archivo, editar, ejecutar un comando…).
struct AgentStep: Identifiable, Equatable, Sendable {
    enum Status: Equatable, Sendable { case running, done, failed }

    let id = UUID()
    let tool: String
    let title: String
    var status: Status
    var toolCallID: String? = nil
}

/// El archivo que está tocando, con las líneas agregadas y quitadas en esta tarea.
struct AgentFileChange: Equatable, Sendable {
    let path: String
    var added: Int
    var removed: Int
    var isWriting: Bool

    var name: String { (path as NSString).lastPathComponent }
}

/// Un subagente que lanzó la sesión (la herramienta `Agent` de Claude Code), quizá en su propio
/// worktree. Sus eventos llegan con el `session_id` de la sesión y su propio `agent_id`.
struct AgentSubagent: Identifiable, Equatable, Sendable {
    let id: String
    /// Lo que le encargó la sesión (`description` de la herramienta `Agent`).
    var title: String?
    /// `general-purpose`, `Explore`…
    var kind: String?
    var cwd: String?
    var state: AgentState = .thinking
    /// El paso en curso o el último que hizo.
    var step: String?
    var startedAt = Date()
    var endedAt: Date?
    var lastEventAt = Date()

    var isWorking: Bool { endedAt == nil }

    /// «General-purpose», «Explore»: lo que se muestra si no hay título.
    var fallbackTitle: String {
        kind.map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? "Subagent"
    }

    /// Trabaja en un worktree aparte (no en el proyecto de la sesión).
    var worktree: String? {
        guard let cwd, cwd.contains("/.claude/worktrees/") || cwd.contains("/worktrees/") else { return nil }
        return (cwd as NSString).lastPathComponent
    }
}

/// Una sesión de un agente (una ventana de Claude Code).
struct AgentSession: Identifiable, Equatable, Sendable {
    static let claudeOrange = Color(red: 0.85, green: 0.47, blue: 0.34)

    let id: String
    let agent: AgentKind
    /// Cuándo apareció: el orden de los puntos de las alas no cambia con cada evento.
    var firstSeenAt = Date()
    var cwd: String?
    var branch: String?
    var state: AgentState = .idle
    var steps: [AgentStep] = []
    var currentFile: AgentFileChange?
    /// Esperando: el aviso ("Claude needs your permission…"). Terminado: el último mensaje del agente.
    /// Falló: qué pasó.
    var lastMessage: String?
    /// Archivos que tocó en esta tarea y el total de líneas agregadas y quitadas.
    var filesTouched: Set<String> = []
    var linesAdded = 0
    var linesRemoved = 0
    /// Cursor: el último mensaje del agente llega en su propio evento, justo antes de `stop`.
    var lastResponse: String?
    /// Cuándo le escribiste por última vez (para el tiempo de la tarea).
    var taskStartedAt: Date?
    var taskEndedAt: Date?
    var lastEventAt = Date()
    /// Lo que le pediste en esta tarea (la primera línea de tu mensaje), para la lista de sesiones.
    var title: String?
    /// Claude Code: el modo de permisos de la sesión (`plan`, `acceptEdits`, `bypassPermissions`…).
    var permissionMode: String?
    /// Los subagentes de esta tarea (los que siguen trabajando y los que ya terminaron).
    var subagents: [AgentSubagent] = []
    /// Lo que se encargó en cada `Agent` que aún no arrancó: `SubagentStart` no trae la descripción, y
    /// llega en el mismo orden.
    var pendingSubagentTitles: [String] = []
    /// Terminó su respuesta con subagentes todavía trabajando (en segundo plano): no está terminada, y
    /// cuando acaban Claude Code le avisa y sigue (`<task-notification>`).
    var waitsForSubagents = false

    var workingSubagents: [AgentSubagent] { subagents.filter(\.isWorking) }

    /// Trabajando ella o alguno de sus subagentes.
    var isBusy: Bool { state.isWorking || subagents.contains(where: \.isWorking) }

    /// Cuántos agentes cuenta en el notch: sus subagentes trabajando o, si no tiene, ella.
    var agentCount: Int { max(1, workingSubagents.count) }

    /// La etiqueta del modo de permisos, si no es el normal.
    var modeBadge: String? {
        switch permissionMode {
        case "bypassPermissions": "bypass"
        case "plan": "plan"
        case "acceptEdits": "auto-edit"
        default: nil
        }
    }

    /// Una línea de lo que hace ahora: el paso en curso, o cómo quedó.
    var activity: String {
        switch state {
        case .waiting: return "Needs you"
        case .done: return "Done"
        case .error: return "Failed"
        case .idle: return "Idle"
        default:
            let working = workingSubagents.count
            if working > 0 { return working == 1 ? "1 subagent working" : "\(working) subagents working" }
            return steps.last(where: { $0.status == .running })?.title ?? state.label
        }
    }

    var projectName: String {
        cwd.map { ($0 as NSString).lastPathComponent } ?? agent.displayName
    }
}

/// Un aviso: el agente terminó, falló o te necesita. Con él el notch se abre solo
/// (NotchViewModel.presentAlert).
struct AgentAlert: Equatable, Sendable {
    enum Kind: Sendable { case done, error, waiting }

    let sessionID: String
    let kind: Kind
    /// Terminó mientras trabajaban varios proveedores. La onda de luz usa el azul de Notchly.
    var fromTeam = false
}

/// Las sesiones de agentes que están corriendo y lo que hace cada una.
///
/// Recibe los eventos de los hooks (por el socket o el simulador) y los convierte en estado:
/// | Evento | Estado |
/// |---|---|
/// | `UserPromptSubmit` | pensando |
/// | `PreToolUse` Read, Grep, Glob, LS, WebFetch, WebSearch | leyendo |
/// | `PreToolUse` Edit, MultiEdit, Write, NotebookEdit | editando |
/// | `PreToolUse` Bash | ejecutando |
/// | `PostToolUse` | pensando (el paso queda ✓) |
/// | `Notification` | necesita tu respuesta (aviso) |
/// | `Stop` | terminado (aviso) |
/// | `StopFailure` | error (aviso) |
/// | `Interrupt` (lo detuviste) | quieta, sin aviso |
/// | `SessionEnd` | se quita |
///
/// Cursor llega traducido a estos mismos eventos (ver `CursorHooks`), más `FileEdit` (el archivo y
/// sus cambios), `AgentResponse` (su último mensaje) e `Interrupted` (lo detuviste).
@MainActor
@Observable
final class AgentSessionStore {
    private(set) var sessions: [String: AgentSession] = [:]

    /// Pasos que se guardan por tarea (la vista muestra los últimos).
    private static let maxSteps = 30
    /// Una sesión sin eventos por este tiempo se quita (Claude Code no siempre avisa al cerrarse).
    private static let staleAfter: TimeInterval = 30 * 60
    /// Una tarea más corta que esto no avisa al terminar: seguramente la estabas mirando.
    private static let minTaskForAlert: TimeInterval = 5

    /// El agente terminó, falló o te necesita.
    var onAlert: ((AgentAlert) -> Void)?
    /// Una sesión que te esperaba ya siguió (respondiste en la terminal) o se cerró.
    var onAlertResolved: ((String) -> Void)?
    /// Elegiste contestar un permiso en la terminal: el notch se cierra aunque la sesión siga esperando.
    var onAlertDismissed: (() -> Void)?

    /// Permisos esperando tu respuesta, uno por sesión (ver AgentPermission).
    private(set) var permissions: [String: AgentPermission] = [:]
    /// Preguntas de `AskUserQuestion` esperando tu respuesta, una por sesión (ver AgentQuestion).
    private(set) var questions: [String: AgentQuestion] = [:]
    /// La conexión con el helper de cada permiso o pregunta, para contestarle.
    private var replies: [UUID: AgentReply] = [:]
    /// La sesión del aviso que abrió el notch: se muestra mientras sigue abierto (ver `focus`).
    private(set) var focusedSessionID: String?
    /// La sesión que elegiste en la lista del área de agentes. Dura hasta que se cierra el notch.
    private(set) var pinnedSessionID: String?
    /// La sesión que se está mostrando (ver `resolveDisplayed`).
    private(set) var displayedSessionID: String?

    private let log = Logger(subsystem: "com.notchly.Notchly", category: "Agents")
    private var cleanupTask: Task<Void, Never>?

    init() {
        cleanupTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                self?.removeStaleSessions()
            }
        }
    }

    // MARK: - Para la UI

    /// La sesión que se muestra, en las alas y en el área de agentes.
    var current: AgentSession? {
        displayedSessionID.flatMap { sessions[$0] }
    }

    /// Todas las sesiones para la lista: primero las que te necesitan, después las que trabajan,
    /// después las demás; dentro de cada grupo, la de actividad más reciente primero.
    var orderedSessions: [AgentSession] {
        sessions.values.sorted { a, b in
            let (ra, rb) = (Self.rank(a.state), Self.rank(b.state))
            return ra != rb ? ra < rb : a.lastEventAt > b.lastEventAt
        }
    }

    /// Los agentes que están trabajando o esperándote, en el orden en que aparecieron (un punto por
    /// cada uno en las alas).
    var activeSessions: [AgentSession] {
        sessions.values.filter { $0.isBusy || $0.state == .waiting }
            .sorted { ($0.firstSeenAt, $0.id) < ($1.firstSeenAt, $1.id) }
    }

    /// Cuántos agentes trabajan, contando cada subagente (una sesión que lanzó 3 cuenta 3): el número
    /// de la bolita junto al notch.
    var activeAgentCount: Int {
        activeSessions.reduce(0) { $0 + $1.agentCount }
    }

    /// Hay activos de más de un proveedor (Claude y Cursor, por ejemplo): las alas muestran el anillo
    /// en vez de la bolita con el número.
    var isMixedTeam: Bool { Set(activeSessions.map(\.agent)).count > 1 }

    /// Estado del equipo mixto: da prioridad al agente que te espera.
    var teamState: AgentState {
        if activeSessions.contains(where: { $0.state == .waiting }) { return .waiting }
        if let state = current?.state, state.isWorking { return state }
        return activeSessions.first?.state ?? .thinking
    }

    /// El notch se abrió por un aviso de esta sesión: se muestra ella hasta que se cierre.
    func focus(_ id: String) {
        guard sessions[id] != nil else { return }
        focusedSessionID = id
        resolveDisplayed()
    }

    /// Mostrar esta sesión (elegida en la lista) hasta que se cierre el notch.
    func pin(_ id: String) {
        guard sessions[id] != nil else { return }
        pinnedSessionID = id
        resolveDisplayed()
    }

    private static func rank(_ state: AgentState) -> Int {
        state == .waiting ? 0 : state.isWorking ? 1 : 2
    }

    /// Elige qué sesión se muestra. No salta de un agente a otro con cada evento: se queda con la que
    /// ya se mostraba mientras siga trabajando.
    /// 1. La que te necesita (si la que se muestra también te necesita, se queda esa).
    /// 2. La que elegiste en la lista.
    /// 3. La del último aviso, mientras el notch está abierto por él.
    /// 4. La que se mostraba, si sigue trabajando.
    /// 5. Otra que esté trabajando (la de actividad más reciente).
    /// 6. La que se mostraba (por ejemplo, la que acaba de terminar), o si ya no está, la más reciente.
    private func resolveDisplayed() {
        let displayed = displayedSessionID.flatMap { sessions[$0] }
        let recent = sessions.values.sorted { $0.lastEventAt > $1.lastEventAt }
        let chosen: AgentSession?
        if let waiting = recent.first(where: { $0.state == .waiting }) {
            chosen = displayed?.state == .waiting ? displayed : waiting
        } else if let pinned = pinnedSessionID.flatMap({ sessions[$0] }) {
            chosen = pinned
        } else if let focused = focusedSessionID.flatMap({ sessions[$0] }) {
            chosen = focused
        } else if let displayed, displayed.state.isWorking {
            chosen = displayed
        } else {
            chosen = recent.first { $0.state.isWorking } ?? displayed ?? recent.first
        }
        if chosen?.id != displayedSessionID {
            log.debug("Showing \(chosen?.id ?? "none", privacy: .public)")
            withAnimation(.smooth(duration: 0.3)) { displayedSessionID = chosen?.id }
        }
    }

    /// Alguna sesión te está esperando.
    var isWaiting: Bool {
        sessions.values.contains { $0.state == .waiting }
    }

    /// El notch se cerró: deja de mostrar primero la sesión del aviso o la que elegiste.
    func clearFocus() {
        focusedSessionID = nil
        pinnedSessionID = nil
        resolveDisplayed()
    }

    var hasSessions: Bool { !sessions.isEmpty }

    /// Hay un agente trabajando o esperándote: se muestra en las alas del notch cerrado.
    var isActive: Bool {
        sessions.values.contains { $0.isBusy || $0.state == .waiting }
    }

    // MARK: - Eventos

    /// Un mensaje crudo del socket. `reply` solo se usa para los permisos y las preguntas; para lo
    /// demás, al soltarlo se cierra la conexión sin respuesta.
    func handle(_ data: Data, reply: AgentReply? = nil) {
        do {
            let event = try JSONDecoder().decode(AgentEvent.self, from: data)
            if event.agent != .claude {
                log.info("Agent event \(event.agent.rawValue, privacy: .public) \(event.hookEventName, privacy: .public) \(event.toolName ?? "-", privacy: .public) waits=\(reply != nil)")
            }
            if event.hookEventName == "PermissionRequest", let reply {
                receivePermission(event, reply: reply)
            }
            if event.asksQuestion {
                // El mismo `PreToolUse` llega también por el hook de siempre: este solo cuenta si la
                // pregunta quedó esperando en el notch.
                guard let reply, receiveQuestion(event, reply: reply) else { return }
            }
            apply(event)
        } catch {
            log.error("Invalid agent event: \(error.localizedDescription)")
        }
    }

    // MARK: - Permisos

    /// El permiso pendiente de una sesión.
    func permission(for sessionID: String) -> AgentPermission? {
        permissions[sessionID]
    }

    /// Lo contestaste en el notch.
    func answer(_ permission: AgentPermission, with answer: AgentPermission.Answer) {
        guard let reply = replies.removeValue(forKey: permission.id) else { return }
        permissions[permission.sessionID] = nil
        reply.send(permission.response(answer))
        log.info("Permission \(String(describing: answer), privacy: .public) for \(permission.tool, privacy: .public)")

        guard var session = sessions[permission.sessionID] else { return }
        if answer == .terminal {
            // Claude Code pregunta ahora en la terminal: la sesión sigue esperando, pero el notch se va.
            onAlertDismissed?()
            return
        }
        session.state = .thinking
        session.lastEventAt = Date()
        withAnimation(.smooth(duration: 0.3)) { sessions[permission.sessionID] = session }
        resolveDisplayed()
        onAlertResolved?(permission.sessionID)
    }

    private func receivePermission(_ event: AgentEvent, reply: AgentReply) {
        // Una pregunta no se contesta con Allow: necesita las respuestas (ver AgentQuestion). Si llega
        // aquí es que la soltaste a la terminal (o el hook de preguntas no está), y ahí se contesta.
        guard NotchSettings.permissionsFromNotch, event.toolName != "AskUserQuestion" else { return reply.send(nil) }
        cancelPermission(for: event.sessionID)
        let permission = AgentPermission(event: event)
        permissions[event.sessionID] = permission
        replies[permission.id] = reply
        let id = permission.id
        // Si el helper se va antes (se cansó de esperar o Claude Code lo cortó), la pregunta se quita.
        reply.watchDisconnect { [weak self] in
            Task { @MainActor in self?.dropPermission(id) }
        }
    }

    /// Ya no hace falta contestar (la sesión siguió por otro lado): se suelta sin decisión.
    private func cancelPermission(for sessionID: String) {
        guard let permission = permissions.removeValue(forKey: sessionID) else { return }
        replies.removeValue(forKey: permission.id)?.send(nil)
    }

    private func dropPermission(_ id: UUID) {
        guard replies.removeValue(forKey: id) != nil,
              let sessionID = permissions.first(where: { $0.value.id == id })?.key else { return }
        permissions[sessionID] = nil
        log.info("Permission request withdrawn (the hook stopped waiting)")
    }

    // MARK: - Preguntas

    /// La pregunta pendiente de una sesión.
    func question(for sessionID: String) -> AgentQuestion? {
        questions[sessionID]
    }

    /// La contestaste en el notch (`answers`: pregunta → respuesta) o elegiste la terminal (`nil`).
    func answer(_ question: AgentQuestion, with answers: [String: String]?) {
        guard let reply = replies.removeValue(forKey: question.id) else { return }
        questions[question.sessionID] = nil
        let response = question.response(answers)
        reply.send(response)
        log.info("Question \(response == nil ? "sent to the terminal" : "answered", privacy: .public)")

        guard var session = sessions[question.sessionID] else { return }
        guard response != nil else {
            // Claude Code pregunta ahora en la terminal: la sesión sigue esperando, pero el notch se va.
            onAlertDismissed?()
            return
        }
        session.state = .thinking
        session.lastEventAt = Date()
        withAnimation(.smooth(duration: 0.3)) { sessions[question.sessionID] = session }
        resolveDisplayed()
        onAlertResolved?(question.sessionID)
    }

    /// Devuelve si la pregunta quedó esperando en el notch. Si no (apagado en Ajustes, o no se
    /// entiende), el helper se suelta sin respuesta y Claude Code pregunta en la terminal.
    private func receiveQuestion(_ event: AgentEvent, reply: AgentReply) -> Bool {
        guard NotchSettings.questionsFromNotch, let question = AgentQuestion(event: event) else {
            reply.send(nil)
            return false
        }
        cancelQuestion(for: event.sessionID)
        questions[event.sessionID] = question
        replies[question.id] = reply
        let id = question.id
        // Se cansó de esperar o Claude Code lo cortó (Esc): la pregunta se quita del notch.
        reply.watchDisconnect { [weak self] in
            Task { @MainActor in self?.dropQuestion(id) }
        }
        return true
    }

    private func cancelQuestion(for sessionID: String) {
        guard let question = questions.removeValue(forKey: sessionID) else { return }
        replies.removeValue(forKey: question.id)?.send(nil)
    }

    private func dropQuestion(_ id: UUID) {
        guard replies.removeValue(forKey: id) != nil,
              let sessionID = questions.first(where: { $0.value.id == id })?.key else { return }
        questions[sessionID] = nil
        log.info("Question withdrawn (the hook stopped waiting)")
    }

    /// Un evento que muestra que el permiso pendiente ya se resolvió en otra parte (por ejemplo,
    /// contestaste en la terminal y la herramienta corrió).
    private func supersedes(_ event: AgentEvent, tool: String, input: [String: JSONValue]?) -> Bool {
        switch event.hookEventName {
        case "UserPromptSubmit", "Stop", "StopFailure", "SessionEnd", "Interrupted":
            return true
        case "PostToolUse", "PostToolUseFailure":
            return event.toolName == tool && event.toolInput == input
        default:
            return false
        }
    }

    func apply(_ event: AgentEvent) {
        guard event.hookEventName != AgentEvent.ignored else { return }
        log.debug("\(event.hookEventName, privacy: .public) \(event.toolName ?? "", privacy: .public) in \(event.sessionID, privacy: .public)")
        var session = sessions[event.sessionID] ?? AgentSession(id: event.sessionID, agent: event.agent)
        // Antes de cambiar el estado: si esta sesión estaba trabajando, cuenta para el equipo.
        let wasMixedTeam = isMixedTeam
        if event.subagentID == nil, let cwd = event.cwd, cwd != session.cwd {
            session.cwd = cwd
            session.branch = Self.gitBranch(in: cwd)
        }
        session.lastEventAt = Date()
        if let mode = event.permissionMode { session.permissionMode = mode }
        let wasWaiting = session.state == .waiting
        if let pending = permissions[event.sessionID], supersedes(event, tool: pending.tool, input: pending.input) {
            cancelPermission(for: event.sessionID)
        }
        if let pending = questions[event.sessionID],
           supersedes(event, tool: "AskUserQuestion", input: pending.input) {
            cancelQuestion(for: event.sessionID)
        }
        var alert: AgentAlert.Kind?

        // Un subagente: lo suyo va a su fila, no a los pasos ni al estado de la sesión.
        if let subagentID = event.subagentID, applySubagent(event, id: subagentID, to: &session) {
            withAnimation(.smooth(duration: 0.3)) { sessions[event.sessionID] = session }
            resolveDisplayed()
            if wasWaiting, session.state != .waiting { onAlertResolved?(event.sessionID) }
            return
        }

        switch event.hookEventName {
        case "SessionStart":
            session.state = .idle

        case "UserPromptSubmit" where Self.isAutomatic(event.prompt):
            // No lo escribiste tú: Claude Code le avisa que terminó algo en segundo plano (un subagente,
            // un comando) o le entrega el informe de un subagente, y sigue con la misma tarea.
            session.state = .thinking
            session.taskEndedAt = nil
            if let id = Self.taskID(in: event.prompt),
               let index = session.subagents.firstIndex(where: { $0.id == id && $0.isWorking }) {
                session.subagents[index].endedAt = Date()
                session.subagents[index].state = .done
            }

        case "UserPromptSubmit":
            // Tarea nueva: empieza de cero. Los subagentes que siguen trabajando se quedan.
            session.subagents.removeAll { !$0.isWorking }
            session.pendingSubagentTitles = []
            session.waitsForSubagents = false
            session.state = .thinking
            session.steps = []
            session.currentFile = nil
            session.lastMessage = nil
            session.filesTouched = []
            session.linesAdded = 0
            session.linesRemoved = 0
            session.lastResponse = nil
            session.taskStartedAt = Date()
            session.taskEndedAt = nil
            session.title = Self.taskTitle(from: event.prompt) ?? session.title

        case "PreToolUse" where event.toolName == "AskUserQuestion" && questions[event.sessionID] != nil:
            // Te espera en el notch. El mismo paso llega dos veces (el hook de siempre y el que espera,
            // en cualquier orden): se anota una vez, y avisa solo el que espera.
            if !session.steps.contains(where: {
                $0.tool == "AskUserQuestion" && $0.status == .running && $0.toolCallID == event.toolCallID
            }) {
                appendStep(AgentStep(tool: "AskUserQuestion", title: Self.title(for: event),
                                     status: .running, toolCallID: event.toolCallID), to: &session)
            }
            session.state = .waiting
            session.lastMessage = questions[event.sessionID]?.summary
            if event.asksQuestion { alert = .waiting }

        case "PreToolUse" where event.toolName == "AskUserQuestion" && event.agent != .claude:
            // Grok, Cursor, Codex y Copilot no avisan de que te preguntan (o solo a veces): el paso
            // mismo es el aviso. Si la pregunta también espera en el notch, ya está en `questions`.
            if !session.steps.contains(where: {
                $0.tool == "AskUserQuestion" && $0.status == .running && $0.toolCallID == event.toolCallID
            }) {
                appendStep(AgentStep(tool: "AskUserQuestion", title: Self.title(for: event),
                                     status: .running, toolCallID: event.toolCallID), to: &session)
            }
            session.state = .waiting
            session.lastMessage = event.toolInput?["questions"]?.array?.first?["question"]?.string
                ?? questions[event.sessionID]?.summary
            alert = .waiting

        case "PreToolUse":
            let tool = event.toolName ?? "Tool"
            if event.agent == .claude, tool == "Agent" || tool == "Task" {
                session.pendingSubagentTitles.append(event.input("description") ?? "")
                session.pendingSubagentTitles = session.pendingSubagentTitles.suffix(10)
            }
            session.state = Self.state(for: tool)
            appendStep(AgentStep(tool: tool, title: Self.title(for: event), status: .running,
                                 toolCallID: event.toolCallID), to: &session)
            Self.trackFile(event, in: &session)

        case "PostToolUse", "PostToolUseFailure":
            let tool = event.toolName ?? "Tool"
            let failed = event.hookEventName == "PostToolUseFailure" || Self.failed(event)
            var next = AgentState.thinking
            if let index = session.steps.lastIndex(where: { step in
                step.tool == tool && step.status == .running && step.toolCallID == event.toolCallID
            }) {
                session.steps[index].status = failed ? .failed : .done
                if event.toolCallID != nil, let active = session.steps.last(where: { $0.status == .running }) {
                    next = active.tool == "AskUserQuestion" ? .waiting : Self.state(for: active.tool)
                }
            } else {
                // Cursor no avisa antes de usar una herramienta: el paso llega ya terminado, y el
                // estado queda en lo que estaba haciendo (leyendo, ejecutando…) hasta el próximo.
                appendStep(AgentStep(tool: tool, title: Self.title(for: event), status: failed ? .failed : .done),
                           to: &session)
                next = Self.state(for: tool)
            }
            session.currentFile?.isWriting = false
            session.state = next
            // Volvió con el resultado de un subagente: ya terminó, aunque no haya llegado su `SubagentStop`.
            if tool == "Agent" || tool == "Task", event.toolResponse?["status"]?.string == "completed",
               let id = event.toolResponse?["agentId"]?.string,
               let index = session.subagents.firstIndex(where: { $0.id == id && $0.isWorking }) {
                session.subagents[index].endedAt = Date()
                session.subagents[index].state = .done
            }

        case "PermissionRequest":
            // Solo si se contesta desde el notch; si no, llega el aviso de siempre (Notification).
            guard let permission = permissions[event.sessionID] else { break }
            session.state = .waiting
            session.lastMessage = "\(permission.title): \(permission.detail)"
            alert = .waiting

        case "Notification":
            // Claude Code avisa de muchas cosas que no son preguntas: "esperando tu mensaje" (idle_prompt)
            // un rato después de terminar, un plugin que se instaló (plugin_notification), otro agente
            // que terminó… Solo cuentan los permisos y los diálogos; un aviso sin tipo, por si acaso, sí.
            guard Self.needsYou(event.notificationType) else {
                // Esperando tu mensaje y aún "trabajando": lo detuviste y no llegó `Interrupt`
                // (Claude Code sin ese hook). Queda quieta, como al detenerla.
                if event.notificationType == "idle_prompt", session.state.isWorking {
                    session.state = .idle
                    session.taskEndedAt = Date()
                    for index in session.steps.indices where session.steps[index].status == .running {
                        session.steps[index].status = .failed
                    }
                }
                break
            }
            session.state = .waiting
            session.lastMessage = event.message
            alert = .waiting

        case "Stop" where !session.workingSubagents.isEmpty:
            // Respondió, pero sus subagentes siguen (en segundo plano): la tarea no terminó. Cuando
            // acaben, Claude Code le avisa y sigue; si no, se cierra sola (ver `finishAfterSubagents`).
            session.waitsForSubagents = true
            session.state = .thinking
            for index in session.steps.indices where session.steps[index].status == .running {
                session.steps[index].status = .done
            }

        case "Stop", "StopFailure":
            let failed = event.hookEventName == "StopFailure"
            session.waitsForSubagents = false
            session.state = failed ? .error : .done
            session.taskEndedAt = Date()
            // Lo que quedó corriendo ya terminó.
            for index in session.steps.indices where session.steps[index].status == .running {
                session.steps[index].status = failed ? .failed : .done
            }
            if failed {
                session.lastMessage = Self.errorMessage(for: event)
                alert = .error
            } else {
                session.lastMessage = (event.lastAssistantMessage ?? session.lastResponse).flatMap(Self.summary)
                let duration = session.taskStartedAt.map { Date().timeIntervalSince($0) } ?? .infinity
                if duration >= Self.minTaskForAlert { alert = .done }
            }

        case "FileEdit":
            // Cursor: el archivo que acaba de editar, con sus líneas.
            Self.trackFile(event, in: &session)
            session.currentFile?.isWriting = false
            session.state = .editing

        case "AgentResponse":
            session.lastResponse = event.lastAssistantMessage

        case "Interrupted":
            // Lo detuviste tú: queda esperando, sin aviso. Sus subagentes también se detienen (si alguno
            // sigue en segundo plano, su próximo evento lo vuelve a poner a trabajar).
            session.state = .idle
            session.taskEndedAt = Date()
            session.waitsForSubagents = false
            for index in session.subagents.indices where session.subagents[index].isWorking {
                session.subagents[index].endedAt = Date()
                session.subagents[index].state = .error
            }
            for index in session.steps.indices where session.steps[index].status == .running {
                session.steps[index].status = .failed
            }

        case "SessionEnd":
            withAnimation(.smooth) { sessions[event.sessionID] = nil }
            if focusedSessionID == event.sessionID { focusedSessionID = nil }
            if pinnedSessionID == event.sessionID { pinnedSessionID = nil }
            resolveDisplayed()
            if wasWaiting { onAlertResolved?(event.sessionID) }
            return

        default:
            break
        }

        withAnimation(.smooth(duration: 0.3)) { sessions[event.sessionID] = session }
        resolveDisplayed()

        if let alert {
            log.info("Alert \(String(describing: alert), privacy: .public) from \(event.sessionID, privacy: .public)")
            onAlert?(AgentAlert(sessionID: event.sessionID, kind: alert, fromTeam: wasMixedTeam))
        } else if wasWaiting, session.state != .waiting {
            log.info("Answered \(event.sessionID, privacy: .public)")
            onAlertResolved?(event.sessionID)
        }
    }

    /// Un evento de un subagente de `session`. Devuelve si ya quedó resuelto; si no (un permiso, un
    /// aviso), sigue como un evento de la sesión: es ella la que te espera.
    private func applySubagent(_ event: AgentEvent, id: String, to session: inout AgentSession) -> Bool {
        let index: Int
        if let existing = session.subagents.firstIndex(where: { $0.id == id }) {
            index = existing
        } else {
            // Nuevo, o uno que ya corría cuando se abrió Notchly.
            var subagent = AgentSubagent(id: id, kind: event.subagentKind, cwd: event.cwd)
            if event.hookEventName == "SubagentStart", !session.pendingSubagentTitles.isEmpty {
                let title = session.pendingSubagentTitles.removeFirst()
                subagent.title = title.isEmpty ? nil : title
            }
            session.subagents.append(subagent)
            index = session.subagents.count - 1
        }
        var subagent = session.subagents[index]
        subagent.lastEventAt = Date()
        if let cwd = event.cwd { subagent.cwd = cwd }
        if let kind = event.subagentKind { subagent.kind = kind }
        defer { session.subagents[index] = subagent }

        switch event.hookEventName {
        case "SubagentStart":
            subagent.state = .thinking
            return true

        case "SubagentStop",
             "PreToolUse" where Self.endsSubagent(event),
             "PostToolUse" where Self.endsSubagent(event):
            subagent.state = .done
            subagent.endedAt = subagent.endedAt ?? Date()
            if session.waitsForSubagents, session.workingSubagents.allSatisfy({ $0.id == id }) {
                finishAfterSubagents(session.id)
            }
            return true

        case "PreToolUse", "PostToolUse", "PostToolUseFailure":
            let tool = event.toolName ?? "Tool"
            let isPre = event.hookEventName == "PreToolUse"
            // Los hooks corren en paralelo y pueden llegar desordenados: el final de una herramienta
            // después de que terminó no lo revive. Empezar otra, sí (seguía en segundo plano después de
            // que lo detuviste, o la sesión le escribió de nuevo).
            guard isPre || subagent.isWorking else { return true }
            subagent.endedAt = nil
            subagent.state = isPre ? Self.state(for: tool) : .thinking
            if isPre { subagent.step = Self.title(for: event) }
            // Le contestaste un permiso: la sesión ya no te espera.
            if session.state == .waiting, permissions[session.id] == nil, questions[session.id] == nil {
                session.state = .thinking
                session.lastMessage = nil
            }
            return true

        case "PermissionRequest", "Notification":
            subagent.state = .waiting
            return false

        default:
            return false
        }
    }

    /// Terminó su respuesta esperando a sus subagentes, y ya acabaron: Claude Code suele avisarle y
    /// sigue (`<task-notification>`). Si en un rato no pasa nada, la tarea se da por terminada.
    private func finishAfterSubagents(_ id: String) {
        let stoppedAt = Date()
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(20))
            guard let self, var session = self.sessions[id], session.waitsForSubagents,
                  session.workingSubagents.isEmpty, session.lastEventAt <= stoppedAt.addingTimeInterval(1) else { return }
            session.waitsForSubagents = false
            session.state = .done
            session.taskEndedAt = Date()
            withAnimation(.smooth(duration: 0.3)) { self.sessions[id] = session }
            self.resolveDisplayed()
            self.onAlert?(AgentAlert(sessionID: id, kind: .done, fromTeam: self.isMixedTeam))
        }
    }

    /// El subagente entrega su informe: es lo último que hace. Algunos (`web-fetch`) no mandan
    /// `SubagentStop`, y sin esto parecerían seguir trabajando hasta que `removeStaleSessions` los quita.
    private static func endsSubagent(_ event: AgentEvent) -> Bool {
        event.toolName == "SubagentHandback"
    }

    /// Un mensaje que Claude Code le manda solo a la sesión, no uno tuyo.
    private static func isAutomatic(_ prompt: String?) -> Bool {
        guard let prompt else { return false }
        return prompt.hasPrefix("<task-notification") || prompt.hasPrefix("<agent-message")
    }

    /// `<task-id>…</task-id>` de un `<task-notification>`: el `agent_id` del subagente que terminó.
    private static func taskID(in prompt: String?) -> String? {
        guard let prompt, let start = prompt.range(of: "<task-id>"),
              let end = prompt.range(of: "</task-id>", range: start.upperBound..<prompt.endIndex) else { return nil }
        return String(prompt[start.upperBound..<end.lowerBound]).trimmingCharacters(in: .whitespaces)
    }

    private func appendStep(_ step: AgentStep, to session: inout AgentSession) {
        session.steps.append(step)
        if session.steps.count > Self.maxSteps { session.steps.removeFirst(session.steps.count - Self.maxSteps) }
    }

    private func removeStaleSessions() {
        // Un subagente sin eventos por 10 minutos ya no está (no siempre llega `SubagentStop`).
        let subagentLimit = Date().addingTimeInterval(-10 * 60)
        for (id, var session) in sessions where session.subagents.contains(where: { $0.isWorking && $0.lastEventAt < subagentLimit }) {
            for index in session.subagents.indices
            where session.subagents[index].isWorking && session.subagents[index].lastEventAt < subagentLimit {
                session.subagents[index].endedAt = Date()
                session.subagents[index].state = .done
            }
            if session.waitsForSubagents, session.workingSubagents.isEmpty {
                session.waitsForSubagents = false
                session.state = .done
                session.taskEndedAt = Date()
            }
            sessions[id] = session
        }
        let limit = Date().addingTimeInterval(-Self.staleAfter)
        let stale = sessions.values.filter { $0.lastEventAt < limit && $0.state != .waiting }
        guard !stale.isEmpty else { return }
        if let focusedSessionID, stale.contains(where: { $0.id == focusedSessionID }) {
            self.focusedSessionID = nil
        }
        if let pinnedSessionID, stale.contains(where: { $0.id == pinnedSessionID }) {
            self.pinnedSessionID = nil
        }
        withAnimation(.smooth) { stale.forEach { sessions[$0.id] = nil } }
        resolveDisplayed()
    }

    /// Un `Notification` de Claude Code que de verdad espera tu respuesta en esta sesión.
    private static func needsYou(_ notificationType: String?) -> Bool {
        switch notificationType {
        case nil, "permission_prompt", "worker_permission_prompt", "elicitation_dialog", "elicitation_url_dialog":
            true
        default:
            false
        }
    }

    // MARK: - De herramienta a estado y texto

    private static func state(for tool: String) -> AgentState {
        switch tool {
        case "Read", "Grep", "Glob", "LS", "WebFetch", "WebSearch", "NotebookRead": .reading
        case "Edit", "MultiEdit", "Write", "NotebookEdit": .editing
        case "Bash", "BashOutput", "KillShell": .running
        default: .thinking
        }
    }

    /// El título de una tarea: la primera línea de tu mensaje, en una sola línea y sin pasarse de largo.
    /// Los mensajes que son solo etiquetas del sistema (`<command-name>…`) no sirven de título.
    static func taskTitle(from prompt: String?) -> String? {
        guard let prompt else { return nil }
        let line = prompt.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty && !$0.hasPrefix("<") }
        guard let line else { return nil }
        let title = line.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return title.count > 70 ? String(title.prefix(69)) + "…" : title
    }

    /// "Leer README.md", "Editar NotchView.swift", "Ejecutar xcodebuild…".
    private static func title(for event: AgentEvent) -> String {
        let file = event.input("file_path").map { ($0 as NSString).lastPathComponent }
        switch event.toolName ?? "" {
        case "Read": return "Read \(file ?? "file")"
        case "Edit", "MultiEdit": return "Edit \(file ?? "file")"
        case "Write": return "Write \(file ?? "file")"
        case "Delete": return "Delete \(file ?? "file")"
        case "NotebookEdit": return "Edit notebook"
        case "Bash":
            let command = event.input("description") ?? event.input("command") ?? "command"
            return "Run \(command)"
        case "Grep": return "Search \"\(event.input("pattern") ?? "")\""
        case "Glob": return "Find files \(event.input("pattern") ?? "")"
        case "WebFetch":
            let host = event.input("url").flatMap { URL(string: $0)?.host() }
            return "Read \(host ?? "a web page")"
        case "WebSearch": return "Search the web \"\(event.input("query") ?? "")\""
        case "Task", "Agent": return "Subagent: \(event.input("description") ?? "task")"
        case "TodoWrite": return "Update the to-do list"
        case "AskUserQuestion": return "Ask you a question"
        case let tool where tool.hasPrefix("MCP:"): return String(tool.dropFirst(4))
        case let tool: return tool
        }
    }

    /// Para el archivo actual: cuál es y cuántas líneas cambian (Edit: viejo vs. nuevo; Write: todo nuevo).
    private static func trackFile(_ event: AgentEvent, in session: inout AgentSession) {
        guard let path = event.input("file_path") else { return }
        let before = session.currentFile?.path == path ? session.currentFile : nil
        var change = session.currentFile?.path == path
            ? session.currentFile!
            : AgentFileChange(path: path, added: 0, removed: 0, isWriting: false)

        switch event.toolName {
        case "Edit":
            change.removed += lineCount(event.input("old_string"))
            change.added += lineCount(event.input("new_string"))
            change.isWriting = true
        case "MultiEdit":
            for edit in event.toolInput?["edits"]?.array ?? [] {
                change.removed += lineCount(edit["old_string"]?.string)
                change.added += lineCount(edit["new_string"]?.string)
            }
            change.isWriting = true
        case "Write":
            change.added += lineCount(event.input("content"))
            change.isWriting = true
        default:
            change.isWriting = false
        }
        session.currentFile = change
        if change.isWriting {
            session.filesTouched.insert(path)
            session.linesAdded += change.added - (before?.added ?? 0)
            session.linesRemoved += change.removed - (before?.removed ?? 0)
        }
    }

    /// El último mensaje del agente tal cual, con sus saltos de línea: la vista lo ordena en titular y
    /// viñetas (AgentSummary).
    private static func summary(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : String(trimmed.prefix(1200))
    }

    /// `StopFailure`: qué falló, en palabras.
    private static func errorMessage(for event: AgentEvent) -> String {
        let reason: String = switch event.error ?? "" {
        case "rate_limit": "You hit your usage limit."
        case "authentication_failed": "You need to log in again."
        case "billing_error": "There's a billing problem."
        case "server_error", "overloaded": "The server didn't respond."
        case "max_output_tokens": "The response was too long."
        default: "Stopped by an API error."
        }
        guard let details = event.errorDetails?.trimmingCharacters(in: .whitespacesAndNewlines),
              !details.isEmpty else { return reason }
        return "\(reason) \(details.prefix(200))"
    }

    private static func lineCount(_ text: String?) -> Int {
        guard let text, !text.isEmpty else { return 0 }
        return text.split(separator: "\n", omittingEmptySubsequences: false).count
    }

    private static func failed(_ event: AgentEvent) -> Bool {
        if case .bool(true) = event.toolResponse?["is_error"] ?? .null { return true }
        if case .bool(true) = event.toolResponse?["interrupted"] ?? .null { return true }
        // Copilot CLI: `tool_result.result_type` es "success", "failure" o "denied".
        if let result = event.toolResponse?["result_type"]?.string, result != "success" { return true }
        return false
    }

    /// La rama de git del proyecto, leyendo `.git/HEAD` (sin ejecutar git).
    private static func gitBranch(in directory: String) -> String? {
        var url = URL(fileURLWithPath: directory)
        for _ in 0..<12 {
            let head = url.appendingPathComponent(".git/HEAD")
            if let text = try? String(contentsOf: head, encoding: .utf8) {
                let line = text.trimmingCharacters(in: .whitespacesAndNewlines)
                return line.hasPrefix("ref: refs/heads/") ? String(line.dropFirst(16)) : String(line.prefix(7))
            }
            let parent = url.deletingLastPathComponent()
            if parent == url { break }
            url = parent
        }
        return nil
    }
}
