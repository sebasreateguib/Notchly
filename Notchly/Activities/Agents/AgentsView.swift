import SwiftUI

/// Área de agentes en el notch abierto, como la tarjeta de Droppy:
/// - Arriba: el agente, el proyecto y la rama, y a la derecha el estado y el tiempo de la tarea.
/// - Izquierda: los últimos pasos (✓ hechos, ▶ en curso). Al terminar o fallar, el último mensaje
///   del agente (o qué falló).
/// - Derecha: el archivo que está tocando con `+N −M`, el aviso si te está esperando, o al terminar
///   el resumen de la tarea (pasos, archivos, líneas).
struct AgentsView: View {
    let store: AgentSessionStore
    /// Si el contenido del notch abierto se ve. Al cerrarse, la lista de sesiones se cierra también.
    var isVisible = true
    /// Lista de todas las sesiones (tocando el "+N" de la cabecera).
    @State private var showsSessions = false

    /// Pasos que caben en la lista.
    private static let visibleSteps = 4

    var body: some View {
        Group {
            if let session = store.current {
                VStack(alignment: .leading, spacing: 10) {
                    header(session)
                    if let permission = store.permission(for: session.id) {
                        // Un permiso pendiente gana a todo: es lo único que necesita algo de ti.
                        PermissionCard(permission: permission, accent: session.agent.color) { answer in
                            store.answer(permission, with: answer)
                        }
                        .transition(.blurReplace)
                    } else if showsSessions {
                        sessionList(current: session)
                            .transition(.blurReplace)
                    } else {
                        detail(session)
                            .transition(.blurReplace)
                    }
                }
                .animation(.smooth(duration: 0.25), value: showsSessions)
                .animation(.smooth(duration: 0.25), value: store.permission(for: session.id)?.id)
            } else {
                emptyState
            }
        }
        .frame(maxWidth: .infinity, maxHeight: MusicPlayerView.artworkSize, alignment: .top)
        .onChange(of: isVisible) { _, visible in
            if !visible { showsSessions = false }
        }
        .onChange(of: store.sessions.count) { _, count in
            if count <= 1 { showsSessions = false }
        }
    }

    // MARK: - Partes

    /// Los pasos (o el resumen al terminar) y la tarjeta de la derecha.
    private func detail(_ session: AgentSession) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Group {
                if session.state.isFinished, let message = session.lastMessage {
                    summary(message, color: session.agent.color)
                } else {
                    steps(session)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .animation(.smooth(duration: 0.3), value: session.state)
            sideCard(session)
                .frame(width: 150)
        }
    }

    /// Una fila por sesión. Tocar una la muestra hasta que se cierre el notch.
    private func sessionList(current: AgentSession) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 4) {
                ForEach(store.orderedSessions) { session in
                    Button {
                        store.pin(session.id)
                        showsSessions = false
                    } label: {
                        sessionRow(session, isCurrent: session.id == current.id)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func sessionRow(_ session: AgentSession, isCurrent: Bool) -> some View {
        HStack(spacing: 8) {
            AgentGlyph(agent: session.agent, state: session.state, size: 14)
                .frame(width: 18, height: 18)
            Text(session.agent.displayName)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
            Text([session.projectName, session.branch].compactMap { $0 }.joined(separator: " · "))
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.45))
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 6)
            Text(session.state.label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(session.state.tint(for: session.agent))
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(.white.opacity(isCurrent ? 0.12 : 0.05)))
        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func header(_ session: AgentSession) -> some View {
        HStack(spacing: 8) {
            AgentGlyph(agent: session.agent, state: session.state, size: 20)
            Text(session.agent.displayName)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
            Text([session.projectName, session.branch].compactMap { $0 }.joined(separator: " · "))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.45))
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 4)
            if store.sessions.count > 1 {
                // Abre y cierra la lista de todas las sesiones.
                Button { showsSessions.toggle() } label: {
                    HStack(spacing: 3) {
                        Text("+\(store.sessions.count - 1)")
                        Image(systemName: showsSessions ? "chevron.up" : "chevron.down")
                            .font(.system(size: 7, weight: .bold))
                    }
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(showsSessions ? 1 : 0.7))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(.white.opacity(showsSessions ? 0.22 : 0.12)))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            elapsed(session)
        }
    }

    /// Tiempo de la tarea: corre mientras trabaja, queda fijo al terminar.
    private func elapsed(_ session: AgentSession) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            if let start = session.taskStartedAt {
                let seconds = Int((session.taskEndedAt ?? context.date).timeIntervalSince(start))
                Text(String(format: "%d:%02d", seconds / 60, seconds % 60))
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(session.state.tint(for: session.agent).opacity(0.9))
            }
        }
    }

    @ViewBuilder
    private func steps(_ session: AgentSession) -> some View {
        let recent = session.steps.suffix(Self.visibleSteps)
        if recent.isEmpty {
            Text(session.state == .idle ? "Waiting for instructions" : session.state.label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.5))
        } else {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(recent) { step in
                    HStack(spacing: 7) {
                        stepIcon(step.status, color: session.agent.color)
                            .frame(width: 12)
                        Text(step.title)
                            .font(.system(size: 12, weight: step.status == .running ? .semibold : .regular))
                            .foregroundStyle(.white.opacity(step.status == .running ? 1 : 0.6))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity),
                                            removal: .opacity))
                }
            }
            .animation(.spring(response: 0.35, dampingFraction: 0.85), value: recent.map(\.id))
        }
    }

    /// El último mensaje del agente: la primera frase como titular y las viñetas como lista, con sus
    /// negritas y `código` (ver AgentSummary). Si no se puede ordenar, el texto tal cual.
    @ViewBuilder
    private func summary(_ message: String, color: Color) -> some View {
        Group {
            if let summary = AgentSummary(message) {
                structuredSummary(summary, color: color)
            } else {
                Text(Self.markdown(message))
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.8))
                    .lineLimit(5)
            }
        }
        .transition(.blurReplace)
    }

    private func structuredSummary(_ summary: AgentSummary, color: Color) -> some View {
        // Caben ~6 líneas: el titular usa 2 y las viñetas una cada una.
        let room = summary.lead == nil ? 5 : 3
        let items = summary.items
        let shown = items.count > room ? Array(items.prefix(room - 1)) : items
        return VStack(alignment: .leading, spacing: 4) {
            if let lead = summary.lead {
                Text(Self.markdown(lead))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(items.isEmpty && summary.paragraphs.isEmpty ? 5 : 2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(shown.indices, id: \.self) { index in
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(shown[index].marker)
                        .font(.system(size: 11, weight: .bold).monospacedDigit())
                        .foregroundStyle(color)
                    Text(Self.markdown(shown[index].text))
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.68))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            if items.count > shown.count {
                Text("+\(items.count - shown.count) more")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.4))
                    .padding(.leading, 11)
            }
            if items.isEmpty, let paragraph = summary.paragraphs.first {
                Text(Self.markdown(paragraph))
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(summary.lead == nil ? 5 : 2)
            }
        }
    }

    private static func markdown(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }

    @ViewBuilder
    private func stepIcon(_ status: AgentStep.Status, color: Color) -> some View {
        switch status {
        case .running:
            Image(systemName: "play.fill")
                .font(.system(size: 9))
                .foregroundStyle(color)
        case .done:
            Image(systemName: "checkmark")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white.opacity(0.45))
        case .failed:
            Image(systemName: "xmark")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.red.opacity(0.85))
        }
    }

    /// Te espera: el aviso. Si no: el archivo actual. Si no hay archivo: el estado.
    @ViewBuilder
    private func sideCard(_ session: AgentSession) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if session.state == .waiting {
                Label("Needs you", systemImage: "bell.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.yellow)
                Text(session.lastMessage ?? "Check the terminal")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.75))
                    .lineLimit(3)
            } else if session.state.isFinished {
                finishedCard(session)
            } else if let file = session.currentFile {
                HStack(spacing: 5) {
                    Image(systemName: "doc.fill")
                        .font(.system(size: 10))
                    Text(file.name)
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .foregroundStyle(session.agent.color)
                HStack(spacing: 6) {
                    Text("+\(file.added)").foregroundStyle(.green)
                    Text("−\(file.removed)").foregroundStyle(.red.opacity(0.9))
                }
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                Text(file.isWriting ? "Saving…" : session.state.label)
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.5))
                if file.isWriting { WorkingBar(color: session.agent.color) }
            } else {
                Text(session.state.label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(session.state.tint(for: session.agent))
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.06)))
        .animation(.smooth(duration: 0.25), value: session.state)
    }

    /// Terminó: ✓ y lo que hizo. Falló: ✕ y lo que alcanzó a hacer.
    @ViewBuilder
    private func finishedCard(_ session: AgentSession) -> some View {
        let failed = session.state == .error
        Label(failed ? "Failed" : "Done", systemImage: failed ? "xmark.circle.fill" : "checkmark.circle.fill")
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(failed ? .red : .green)
        let steps = session.steps.count
        Text(steps == 1 ? "1 step" : "\(steps) steps")
            .font(.system(size: 11))
            .foregroundStyle(.white.opacity(0.75))
        if !session.filesTouched.isEmpty {
            let files = session.filesTouched.count
            HStack(spacing: 6) {
                Text(files == 1 ? "1 file" : "\(files) files")
                    .foregroundStyle(.white.opacity(0.75))
                Text("+\(session.linesAdded)").foregroundStyle(.green)
                Text("−\(session.linesRemoved)").foregroundStyle(.red.opacity(0.9))
            }
            .font(.system(size: 11).monospacedDigit())
        }
        if !failed, session.lastMessage == nil {
            Text(session.state.label)
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.5))
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "sparkle")
                .font(.system(size: 22))
            Text("No agents working")
                .font(.system(size: 13, weight: .medium))
        }
        .foregroundStyle(.white.opacity(0.5))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Barra de progreso sin fin (no sabemos cuánto falta): un tramo que va y viene.
private struct WorkingBar: View {
    let color: Color

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
            let phase = (sin(context.date.timeIntervalSinceReferenceDate * 2.4) + 1) / 2
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.12))
                    Capsule().fill(color)
                        .frame(width: proxy.size.width * 0.35)
                        .offset(x: proxy.size.width * 0.65 * phase)
                }
            }
            .frame(height: 3)
        }
    }
}

/// Lo que el agente quiere hacer, con los botones para contestar:
/// - **Allow**: solo esta vez.
/// - **Always allow**: agrega la regla que sugiere Claude Code (si hay una).
/// - **Deny**: el agente sigue sin hacerlo.
/// - **Terminal**: no decide aquí; Claude Code pregunta en la terminal como siempre.
private struct PermissionCard: View {
    let permission: AgentPermission
    let accent: Color
    let onAnswer: (AgentPermission.Answer) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: permission.symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.yellow)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(.yellow.opacity(0.14)))
                VStack(alignment: .leading, spacing: 3) {
                    Text(permission.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if !permission.detail.isEmpty {
                        Text(permission.detail)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.72))
                            .lineLimit(2)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 6) {
                Button("Terminal") { onAnswer(.terminal) }
                    .buttonStyle(PermissionButtonStyle(kind: .quiet))
                    .help("Answer in the terminal instead")
                Spacer(minLength: 4)
                if let rule = permission.alwaysRule {
                    Button("Always allow") { onAnswer(.allowAlways) }
                        .buttonStyle(PermissionButtonStyle(kind: .secondary))
                        .help("Allow now and add: \(rule)")
                }
                Button("Deny") { onAnswer(.deny) }
                    .buttonStyle(PermissionButtonStyle(kind: .secondary))
                Button("Allow") { onAnswer(.allow) }
                    .buttonStyle(PermissionButtonStyle(kind: .primary))
            }
        }
    }
}

private struct PermissionButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, quiet }
    let kind: Kind

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(kind == .primary ? .black : .white.opacity(kind == .quiet ? 0.5 : 0.9))
            .padding(.horizontal, kind == .quiet ? 4 : 12)
            .padding(.vertical, 5)
            .background {
                if kind != .quiet {
                    Capsule().fill(kind == .primary ? .white : .white.opacity(0.13))
                }
            }
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.7 : 1)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.smooth(duration: 0.12), value: configuration.isPressed)
    }
}
