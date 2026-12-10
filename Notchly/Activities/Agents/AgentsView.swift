import SwiftUI

/// Área de agentes en el notch abierto. Tres niveles:
/// - La vista general (`AgentsOverview`): siempre está; las sesiones y lo que te queda de cada proveedor.
/// - El detalle de un proveedor (`ProviderDetailView`), al tocarlo en los límites de abajo: todo su uso
///   de los últimos 30 días. El notch abierto crece para que quepa.
/// - El detalle de una sesión, al tocarla (o cuando algo te necesita):
///   - Arriba: el agente, el proyecto y la rama, y a la derecha el estado y el tiempo de la tarea.
///   - Izquierda: los últimos pasos (✓ hechos, ▶ en curso). Al terminar o fallar, el último mensaje
///     del agente (o qué falló).
///   - Derecha: el archivo que está tocando con `+N −M`, el aviso si te está esperando, o al terminar
///     el resumen de la tarea (pasos, archivos, líneas).
struct AgentsView: View {
    let store: AgentSessionStore
    let usage: ProviderUsageService
    /// Si el contenido del notch abierto se ve. Al cerrarse, se vuelve a la vista general.
    var isVisible = true
    /// El notch tiene el teclado (escribiendo una respuesta a una pregunta).
    var isTyping = false
    /// Pide o suelta el teclado.
    var onTyping: (Bool) -> Void = { _ in }
    /// El contenido necesita otro tamaño (el detalle de un proveedor, una pregunta) o vuelve al de
    /// siempre (`nil`): el notch crece o se achica.
    var onExpand: (CGSize?) -> Void = { _ in }
    /// El proveedor cuyo detalle se ve (y no la vista general ni una sesión).
    @State private var selectedProvider: AgentKind?
    /// Se está viendo el detalle de una sesión (y no la vista general).
    @State private var showsDetail = false
    /// La sesión que tocaste. Sin ella, la que más necesita algo de ti (permiso, aviso) o la última.
    @State private var selectedSessionID: String?
    /// El permiso que acabas de contestar: su tarjeta se queda un momento con el botón confirmado
    /// ("✓ Allowed", "Denied"…) antes de dar paso a lo siguiente. La respuesta al agente ya salió.
    @State private var settled: SettledPermission?
    /// Lo mismo con la pregunta que acabas de contestar.
    @State private var settledQuestion: AgentQuestion?
    /// Lo que mide el detalle con una pregunta (el notch crece a esto).
    @State private var questionHeight: CGFloat = 0

    private struct SettledPermission {
        let permission: AgentPermission
        let answer: AgentPermission.Answer
    }

    /// Cuánto se ve la confirmación.
    private static let settleDuration: Duration = .milliseconds(950)

    /// Pasos que caben en la lista.
    private static let visibleSteps = 4

    var body: some View {
        Group {
            if let kind = selectedProvider, let provider = usage.providers.first(where: { $0.agent == kind }) {
                ProviderDetailView(provider: provider, usage: usage, onBack: closeProvider)
                    .transition(.blurReplace)
            } else if showsDetail, let session = detailSession {
                VStack(alignment: .leading, spacing: 10) {
                    header(session)
                    if let permission = shownPermission(for: session.id) {
                        // Un permiso pendiente gana a todo: es lo único que necesita algo de ti.
                        PermissionCard(
                            permission: permission,
                            accent: session.agent.color,
                            settledAnswer: settled?.permission.id == permission.id ? settled?.answer : nil
                        ) { choice in
                            reply(to: permission, with: choice)
                        }
                        .id(permission.id)
                        .transition(.blurReplace)
                    } else if let question = shownQuestion(for: session.id) {
                        QuestionCard(
                            question: question,
                            accent: session.agent.color,
                            isSettled: settledQuestion?.id == question.id,
                            isTyping: isTyping,
                            onTyping: onTyping
                        ) { answers in
                            reply(to: question, with: answers)
                        }
                        .id(question.id)
                        .transition(.blurReplace)
                    } else {
                        detail(session)
                            .transition(.blurReplace)
                    }
                }
                // Con una pregunta, el detalle toma su alto natural y el notch crece a eso.
                .fixedSize(horizontal: false, vertical: shownQuestion(for: session.id) != nil)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                    questionHeight = height
                    updateQuestionSize()
                }
                .animation(.smooth(duration: 0.25), value: shownPermission(for: session.id)?.id)
                .animation(.smooth(duration: 0.25), value: shownQuestion(for: session.id)?.id)
                .transition(.blurReplace)
            } else {
                AgentsOverview(sessions: store.orderedSessions, usage: usage, onSelect: { session in
                    selectedSessionID = session.id
                    showsDetail = true
                }, onSelectProvider: openProvider)
                .transition(.blurReplace)
            }
        }
        .animation(.smooth(duration: 0.25), value: showsDetail)
        .animation(.smooth(duration: 0.25), value: selectedProvider)
        .frame(maxWidth: .infinity, maxHeight: maxHeight, alignment: .top)
        .onAppear {
            // Al volver a esta área, siempre con su tamaño normal (o el de la pregunta que espera).
            onExpand(nil)
            openDetailIfNeeded()
            updateQuestionSize()
        }
        .onChange(of: questionShown) { _, _ in updateQuestionSize() }
        .onChange(of: isVisible) { _, visible in
            if visible {
                openDetailIfNeeded()
            } else {
                // El notch se está cerrando (él mismo vuelve a su tamaño): solo se suelta lo que se veía.
                showsDetail = false
                selectedSessionID = nil
                selectedProvider = nil
            }
        }
        // Algo te necesita (un permiso, un aviso): se va directo a esa sesión.
        .onChange(of: store.permissions.count) { _, count in
            if count > 0 { openNeedyDetail() }
        }
        .onChange(of: store.questions.count) { _, count in
            if count > 0 { openNeedyDetail() }
        }
        .onChange(of: store.focusedSessionID) { _, id in
            if id != nil { openNeedyDetail() }
        }
        // La sesión que se veía se fue: de vuelta a la vista general.
        .onChange(of: detailSession == nil) { _, gone in
            if gone { showsDetail = false }
        }
    }

    /// La sesión del detalle: la que tocaste o, si no, la que más necesita algo de ti.
    private var detailSession: AgentSession? {
        selectedSessionID.flatMap { store.sessions[$0] } ?? store.current
    }

    private func openDetailIfNeeded() {
        if store.focusedSessionID != nil || !store.permissions.isEmpty || !store.questions.isEmpty {
            openNeedyDetail()
        }
    }

    private func openNeedyDetail() {
        selectedSessionID = nil
        showsDetail = true
        closeProvider()
    }

    private func closeDetail() {
        showsDetail = false
        selectedSessionID = nil
    }

    private func openProvider(_ agent: AgentKind) {
        showsDetail = false
        selectedSessionID = nil
        selectedProvider = agent
        onExpand(NotchGeometry.agentsExpandedSize)
    }

    private func closeProvider() {
        guard selectedProvider != nil else { return }
        selectedProvider = nil
        onExpand(nil)
        updateQuestionSize()
    }

    // MARK: - Permisos

    /// El permiso a mostrar: el que acabas de contestar (mientras dura su confirmación) o el pendiente.
    private func shownPermission(for sessionID: String) -> AgentPermission? {
        if let settled, settled.permission.sessionID == sessionID { return settled.permission }
        return store.permission(for: sessionID)
    }

    private func reply(to permission: AgentPermission, with answer: AgentPermission.Answer) {
        store.answer(permission, with: answer)
        // «Terminal» no decide nada: no hay nada que confirmar.
        guard answer != .terminal else { return }
        withAnimation(.smooth(duration: 0.2)) {
            settled = SettledPermission(permission: permission, answer: answer)
        }
        Task {
            try? await Task.sleep(for: Self.settleDuration)
            guard settled?.permission.id == permission.id else { return }
            withAnimation(.smooth(duration: 0.25)) { settled = nil }
        }
    }

    // MARK: - Preguntas

    /// La pregunta a mostrar: la que acabas de contestar (mientras dura su confirmación) o la pendiente.
    /// Un permiso pendiente va antes.
    private func shownQuestion(for sessionID: String) -> AgentQuestion? {
        guard shownPermission(for: sessionID) == nil else { return nil }
        if let settledQuestion, settledQuestion.sessionID == sessionID { return settledQuestion }
        return store.question(for: sessionID)
    }

    /// Se ve una pregunta en el detalle.
    private var questionShown: Bool {
        selectedProvider == nil && showsDetail && detailSession.flatMap { shownQuestion(for: $0.id) } != nil
    }

    private var maxHeight: CGFloat {
        if selectedProvider != nil { return NotchGeometry.agentsExpandedSize.height }
        return questionShown ? NotchGeometry.maxOpenHeight : MusicPlayerView.artworkSize
    }

    /// Con una pregunta, el notch crece a lo que mide; sin ella, vuelve a su tamaño.
    private func updateQuestionSize() {
        guard selectedProvider == nil else { return }
        if questionShown, questionHeight > 0 {
            onExpand(CGSize(width: NotchGeometry.agentsQuestionWidth,
                            height: max(MusicPlayerView.artworkSize, questionHeight.rounded(.up))))
        } else if !questionShown {
            onExpand(nil)
        }
    }

    private func reply(to question: AgentQuestion, with answers: [String: String]?) {
        onTyping(false)
        store.answer(question, with: answers)
        // «Terminal» no contesta nada: no hay nada que confirmar.
        guard answers != nil else { return }
        withAnimation(.smooth(duration: 0.2)) { settledQuestion = question }
        Task {
            try? await Task.sleep(for: Self.settleDuration)
            guard settledQuestion?.id == question.id else { return }
            withAnimation(.smooth(duration: 0.25)) { settledQuestion = nil }
        }
    }

    // MARK: - Partes

    /// Los pasos (o el resumen al terminar) y la tarjeta de la derecha.
    private func detail(_ session: AgentSession) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Group {
                if session.state.isFinished, let message = session.lastMessage {
                    summary(message, color: session.agent.color)
                } else if !session.subagents.isEmpty {
                    subagents(session)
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

    private func header(_ session: AgentSession) -> some View {
        HStack(spacing: 8) {
            // De vuelta a la vista general.
            Button(action: closeDetail) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(width: 18, height: 18)
                    .background(Circle().fill(.white.opacity(0.12)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Back to sessions")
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

    /// Los subagentes de la tarea, uno por fila: qué se le encargó y qué hace ahora (o cómo quedó).
    /// Los que trabajan, primero.
    @ViewBuilder
    private func subagents(_ session: AgentSession) -> some View {
        let all = session.subagents.sorted { ($0.isWorking ? 0 : 1, $0.startedAt) < ($1.isWorking ? 0 : 1, $1.startedAt) }
        // Caben 3 filas de dos líneas; con más, 2 y «+N more».
        let shown = all.prefix(all.count > 3 ? 2 : 3)
        VStack(alignment: .leading, spacing: 5) {
            ForEach(shown) { subagent in
                HStack(spacing: 7) {
                    subagentIcon(subagent, color: session.agent.color)
                        .frame(width: 12)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(subagent.title ?? subagent.fallbackTitle)
                            .font(.system(size: 12, weight: subagent.isWorking ? .semibold : .regular))
                            .foregroundStyle(.white.opacity(subagent.isWorking ? 1 : 0.6))
                        if subagent.isWorking, let detail = subagentDetail(subagent) {
                            Text(detail)
                                .font(.system(size: 10))
                                .foregroundStyle(subagent.state == .waiting ? .yellow : .white.opacity(0.45))
                        }
                    }
                    .lineLimit(1)
                    .truncationMode(.tail)
                }
                .transition(.opacity)
            }
            if all.count > shown.count {
                Text("+\(all.count - shown.count) more")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.4))
                    .padding(.leading, 19)
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: shown.map(\.id))
        .animation(.smooth(duration: 0.25), value: shown.map(\.state))
    }

    /// «Run xcodebuild · agent-a494fd2f»: el paso en curso y, si trabaja en otro worktree, cuál.
    private func subagentDetail(_ subagent: AgentSubagent) -> String? {
        let step = subagent.state == .waiting ? "Needs you" : (subagent.step ?? subagent.state.label)
        return [step, subagent.worktree].compactMap { $0 }.joined(separator: " · ")
    }

    @ViewBuilder
    private func subagentIcon(_ subagent: AgentSubagent, color: Color) -> some View {
        if subagent.isWorking {
            Image(systemName: subagent.state == .waiting ? "bell.fill" : "play.fill")
                .font(.system(size: 9))
                .foregroundStyle(subagent.state == .waiting ? .yellow : color)
        } else {
            stepIcon(subagent.state == .error ? .failed : .done, color: color)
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
            } else if !session.subagents.isEmpty {
                // Con subagentes: cuántos siguen y cuántos acabaron.
                let working = session.workingSubagents.count
                let finished = session.subagents.count - working
                Label(working == 1 ? "1 subagent" : "\(working) subagents", systemImage: "person.2.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(session.agent.color)
                if finished > 0 {
                    Text("\(finished) finished")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.75))
                }
                Text(session.waitsForSubagents ? "Waiting for them…" : session.state.label)
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.5))
                if working > 0 { WorkingBar(color: session.agent.color) }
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
///
/// Al contestar, el botón elegido se queda confirmado (verde «✓ Allowed», rojo «Denied»…) mientras la
/// tarjeta sigue un momento a la vista (`settledAnswer`). Los demás botones dejan de responder.
private struct PermissionCard: View {
    let permission: AgentPermission
    let accent: Color
    /// La respuesta que ya diste: la tarjeta se muestra confirmada, sin poder contestar otra vez.
    var settledAnswer: AgentPermission.Answer?
    let onAnswer: (AgentPermission.Answer) -> Void

    private var isSettled: Bool { settledAnswer != nil }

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
                    .opacity(isSettled ? 0 : 1)
                Spacer(minLength: 4)
                if let rule = permission.alwaysRule {
                    Button(settledAnswer == .allowAlways ? "✓ Always" : "Always allow") { onAnswer(.allowAlways) }
                        .buttonStyle(PermissionButtonStyle(kind: .secondary, pressTint: .green, confirmation: confirmation(for: .allowAlways)))
                        .help("Allow now and add: \(rule)")
                }
                Button(settledAnswer == .deny ? "Denied" : "Deny") { onAnswer(.deny) }
                    .buttonStyle(PermissionButtonStyle(kind: .secondary, pressTint: .red, confirmation: confirmation(for: .deny)))
                Button(settledAnswer == .allow ? "✓ Allowed" : "Allow") { onAnswer(.allow) }
                    .buttonStyle(PermissionButtonStyle(kind: .primary, pressTint: .green, confirmation: confirmation(for: .allow)))
            }
            // Contestado: nada más que tocar. El botón elegido sigue pintado; los otros no responden.
            .disabled(isSettled)
            .animation(.smooth(duration: 0.25), value: settledAnswer)
        }
    }

    private func confirmation(for answer: AgentPermission.Answer) -> PermissionButtonStyle.Confirmation {
        guard let settledAnswer else { return .none }
        if settledAnswer == answer { return answer == .deny ? .denied : .allowed }
        return .other
    }
}

struct PermissionButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, quiet }
    /// Cómo queda el botón después de contestar.
    enum Confirmation {
        case none
        /// El que elegiste para permitir: verde.
        case allowed
        /// El que elegiste para negar: rojo.
        case denied
        /// Los demás: igual que antes, sin responder.
        case other
    }

    enum Tint { case green, red }

    let kind: Kind
    /// El color al que se adelanta el botón al pulsarlo. `nil`: solo se aprieta.
    var pressTint: Tint?
    var confirmation: Confirmation = .none

    private static let green = Color(red: 0.30, green: 0.86, blue: 0.52)
    private static let red = Color(red: 0.90, green: 0.32, blue: 0.28)

    /// El color que el botón toma al pulsarlo (y al confirmarse). `nil`: no cambia de color.
    private var tone: Color? {
        switch confirmation {
        case .allowed: Self.green
        case .denied: Self.red
        case .none, .other: nil
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        let confirmed = confirmation == .allowed || confirmation == .denied
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(foreground(confirmed: confirmed))
            .contentTransition(.interpolate)
            .padding(.horizontal, kind == .quiet ? 4 : 12)
            .padding(.vertical, 5)
            .background {
                if kind != .quiet {
                    Capsule().fill(fill(pressed: configuration.isPressed, confirmed: confirmed))
                }
            }
            .contentShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.smooth(duration: 0.12), value: configuration.isPressed)
            .animation(.smooth(duration: 0.25), value: confirmation)
    }

    private func foreground(confirmed: Bool) -> Color {
        if confirmed { return confirmation == .denied ? .white : .black.opacity(0.85) }
        return kind == .primary ? .black : .white.opacity(kind == .quiet ? 0.5 : 0.9)
    }

    private func fill(pressed: Bool, confirmed: Bool) -> Color {
        if confirmed { return tone ?? .white }
        switch (pressed, pressTint) {
        case (true, .green): return Self.green.opacity(0.75)
        case (true, .red): return Self.red.opacity(0.4)
        default: break
        }
        return kind == .primary ? .white : .white.opacity(0.13)
    }
}
