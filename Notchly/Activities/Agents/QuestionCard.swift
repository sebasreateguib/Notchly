import SwiftUI

/// Una pregunta del agente (`AskUserQuestion`) para contestar desde el notch:
/// - La pregunta y sus opciones, cada una con su descripción. Tocar una la elige (con varias
///   preguntas, pasa a la siguiente; con la última, contesta). Si la descripción no cabe en una
///   línea, la flechita de la derecha la abre entera sin elegir la opción.
/// - Si la pregunta deja elegir varias, las opciones se marcan y se contesta con **Submit**.
/// - **Something else…** se vuelve un campo para escribir tu propia respuesta (el notch toma el
///   teclado solo mientras escribes; ↩ contesta, esc vuelve).
/// - **Terminal**: no contesta aquí; Claude Code pregunta en la terminal como siempre.
///
/// Al contestar, la opción elegida queda marcada un momento (`isSettled`) antes de dar paso a lo
/// siguiente. La respuesta al agente ya salió.
struct QuestionCard: View {
    let question: AgentQuestion
    let accent: Color
    /// Ya contestada: se ve lo que elegiste, sin poder tocar nada.
    var isSettled = false
    /// El notch tiene el teclado (lo suelta, por ejemplo, si haces clic en otra app).
    var isTyping = false
    /// Pide (o suelta) el teclado para escribir.
    var onTyping: (Bool) -> Void = { _ in }
    /// `answers`: pregunta → respuesta. `nil`: a la terminal.
    let onAnswer: ([String: String]?) -> Void

    /// La pregunta que se ve (con varias, una a la vez).
    @State private var page = 0
    /// Las opciones elegidas en cada pregunta.
    @State private var picked: [String: Set<String>] = [:]
    /// Lo que escribiste en cada pregunta.
    @State private var written: [String: String] = [:]
    @State private var isWriting = false
    @State private var draft = ""
    @State private var hovered: String?
    /// La opción con la descripción abierta entera (una a la vez, para que el notch no crezca de más).
    @State private var expanded: String?
    /// Cuánto miden las descripciones en una línea sin cortar, y cuánto se ven: si no caben, sale la
    /// flechita para abrirlas.
    @State private var naturalWidths: [String: CGFloat] = [:]
    @State private var shownWidths: [String: CGFloat] = [:]
    @FocusState private var isFieldFocused: Bool

    private var item: AgentQuestion.Item { question.items[min(page, question.items.count - 1)] }
    private var isLastPage: Bool { page >= question.items.count - 1 }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Solo la pregunta: la etiqueta corta (`header`) no aporta nada aquí. Con varias, a la
            // derecha va en cuál vas.
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(item.question)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if question.items.count > 1 {
                    Text("\(page + 1) of \(question.items.count)")
                        .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.4))
                }
                terminalButton
            }
            VStack(spacing: 5) {
                ForEach(item.options) { option in
                    optionRow(option)
                }
                otherRow
            }
            if item.multiSelect || page > 0 || isSettled {
                footer
            }
        }
        .id(page)
        .transition(.blurReplace)
        .animation(.smooth(duration: 0.25), value: page)
        .onChange(of: page) { expanded = nil }
        .disabled(isSettled)
        .onChange(of: isTyping) { _, typing in
            // Perdió el teclado por fuera (clic en otra app): lo escrito se guarda para seguir luego.
            if !typing, isWriting { isWriting = false }
        }
    }

    // MARK: - Opciones

    private func optionRow(_ option: AgentQuestion.Item.Option) -> some View {
        let isPicked = picked[item.question]?.contains(option.label) == true
        let isExpanded = expanded == option.label
        let key = "\(item.question)\u{0}\(option.label)"
        let isCut = (naturalWidths[key] ?? 0) > (shownWidths[key] ?? .infinity) + 0.5
        let showsMore = option.description != nil && (isCut || isExpanded)
        return HStack(alignment: .top, spacing: 0) {
            Button {
                choose(option.label)
            } label: {
                // La opción y, debajo, su descripción: una línea, o entera si la abriste.
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(option.label)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(isExpanded ? nil : 1)
                            .fixedSize(horizontal: false, vertical: isExpanded)
                        if let description = option.description {
                            Text(description)
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(isExpanded ? 0.62 : 0.42))
                                .lineLimit(isExpanded ? nil : 1)
                                .truncationMode(.tail)
                                .fixedSize(horizontal: false, vertical: isExpanded)
                                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                                    shownWidths[key] = width
                                }
                                .overlay(alignment: .topLeading) {
                                    // Lo que mediría sin cortarse (no se ve ni ocupa lugar).
                                    Text(description)
                                        .font(.system(size: 11))
                                        .fixedSize()
                                        .hidden()
                                        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                                            naturalWidths[key] = width
                                        }
                                }
                        }
                    }
                    Spacer(minLength: 0)
                    if item.multiSelect || isPicked {
                        Image(systemName: isPicked ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(isPicked ? AnyShapeStyle(accent) : AnyShapeStyle(.white.opacity(0.25)))
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .padding(.leading, 11)
                .padding(.trailing, showsMore ? 2 : 11)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableRowStyle())
            if showsMore {
                // Abre o cierra la descripción entera, sin elegir la opción.
                Button {
                    withAnimation(.smooth(duration: 0.25)) {
                        expanded = isExpanded ? nil : option.label
                    }
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white.opacity(hovered == option.label ? 0.75 : 0.45))
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                        .frame(width: 26, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableRowStyle())
                .padding(.trailing, 4)
                .help(isExpanded ? "Show less" : "Show the whole description")
                .transition(.opacity)
            }
        }
        .background(rowBackground(isPicked: isPicked, isHovered: hovered == option.label))
        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .onHover { inside in
            hovered = inside ? option.label : (hovered == option.label ? nil : hovered)
        }
        .help(option.description.map { "\(option.label): \($0)" } ?? option.label)
        .animation(.smooth(duration: 0.18), value: isPicked)
    }

    /// «Something else…»: tu propia respuesta. Escribiendo, es un campo de texto.
    @ViewBuilder
    private var otherRow: some View {
        let saved = written[item.question]
        if isWriting {
            HStack(spacing: 8) {
                Image(systemName: "pencil")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.5))
                TextField("Type your answer", text: $draft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.white)
                    .focused($isFieldFocused)
                    .onSubmit(commitDraft)
                    .onExitCommand(perform: stopWriting)
                Button(action: commitDraft) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(.white.opacity(trimmedDraft.isEmpty ? 0.3 : 1)))
                }
                .buttonStyle(.plain)
                .disabled(trimmedDraft.isEmpty)
                .help("Send (↩)")
            }
            .padding(.leading, 11)
            .padding(.trailing, 6)
            .frame(minHeight: Self.otherHeight)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(.white.opacity(0.06))
                    .strokeBorder(accent.opacity(0.7), lineWidth: 1)
            )
            .transition(.opacity)
        } else {
            Button(action: startWriting) {
                HStack(spacing: 8) {
                    Image(systemName: "pencil")
                        .font(.system(size: 12, weight: .medium))
                    Text(saved ?? "Something else…")
                        .font(.system(size: 12.5, weight: saved == nil ? .regular : .semibold))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 0)
                    if saved != nil {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(accent)
                    }
                }
                .foregroundStyle(.white.opacity(saved == nil ? 0.55 : 1))
                .padding(.horizontal, 11)
                .frame(maxWidth: .infinity, minHeight: Self.otherHeight, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(.white.opacity(hovered == Self.otherID ? 0.05 : 0))
                        .strokeBorder(.white.opacity(0.14), lineWidth: 1)
                )
                .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            .buttonStyle(PressableRowStyle())
            .onHover { inside in
                hovered = inside ? Self.otherID : (hovered == Self.otherID ? nil : hovered)
            }
            .help("Write your own answer")
        }
    }

    private static let otherID = "\u{0}other"
    /// El alto de «Something else…» (y de su campo): casi el de una opción con descripción.
    private static let otherHeight: CGFloat = 36

    private func rowBackground(isPicked: Bool, isHovered: Bool) -> some View {
        RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(.white.opacity(isPicked ? 0.13 : isHovered ? 0.1 : 0.065))
            .strokeBorder(isPicked ? accent.opacity(0.65) : .clear, lineWidth: 1)
    }

    // MARK: - Abajo

    /// «Terminal», junto a la pregunta: no contesta aquí; Claude Code pregunta en la terminal.
    private var terminalButton: some View {
        Button {
            stopWriting()
            onAnswer(nil)
        } label: {
            Label("Terminal", systemImage: "terminal")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.55))
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Capsule().fill(.white.opacity(0.09)))
                .contentShape(Capsule())
        }
        .buttonStyle(PressableRowStyle())
        .help("Answer in the terminal instead")
        .opacity(isSettled ? 0 : 1)
    }

    /// Solo cuando hace falta: Back (con varias preguntas) y Submit (con casillas), o el ✓ al contestar.
    private var footer: some View {
        HStack(spacing: 6) {
            if page > 0, !isWriting, !isSettled {
                Button("Back") {
                    stopWriting()
                    page -= 1
                }
                .buttonStyle(PermissionButtonStyle(kind: .quiet))
            }
            Spacer(minLength: 4)
            if item.multiSelect {
                Button(isLastPage ? "Submit" : "Next", action: advance)
                    .buttonStyle(PermissionButtonStyle(kind: .primary, pressTint: .green,
                                                       confirmation: isSettled ? .allowed : .none))
                    .disabled(answer(for: item) == nil)
                    .opacity(answer(for: item) == nil ? 0.45 : 1)
            } else if isSettled {
                Label("Sent", systemImage: "checkmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.green)
                    .transition(.opacity)
            }
        }
    }

    // MARK: - Contestar

    private var trimmedDraft: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// La respuesta a una pregunta: lo que elegiste (en el orden de las opciones) y lo que escribiste.
    private func answer(for item: AgentQuestion.Item) -> String? {
        let chosen = item.options.map(\.label).filter { picked[item.question]?.contains($0) == true }
        let parts = chosen + [written[item.question]].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    private func choose(_ label: String) {
        stopWriting()
        if item.multiSelect {
            var set = picked[item.question] ?? []
            if set.contains(label) { set.remove(label) } else { set.insert(label) }
            picked[item.question] = set
        } else {
            picked[item.question] = [label]
            written[item.question] = nil
            advance()
        }
    }

    private func startWriting() {
        draft = written[item.question] ?? ""
        isWriting = true
        onTyping(true)
        // El campo se enfoca cuando la ventana ya tiene el teclado.
        Task {
            try? await Task.sleep(for: .milliseconds(60))
            isFieldFocused = true
        }
    }

    private func stopWriting() {
        guard isWriting else { return }
        isWriting = false
        isFieldFocused = false
        onTyping(false)
    }

    private func commitDraft() {
        let text = trimmedDraft
        guard !text.isEmpty else { return }
        written[item.question] = text
        if !item.multiSelect { picked[item.question] = nil }
        stopWriting()
        if !item.multiSelect { advance() }
    }

    /// A la siguiente pregunta, o con la última, contesta todas.
    private func advance() {
        guard answer(for: item) != nil else { return }
        if !isLastPage {
            page += 1
            return
        }
        var answers: [String: String] = [:]
        for item in question.items {
            guard let answer = answer(for: item) else {
                // Falta una (volviste atrás y la cambiaste): se va a esa.
                page = question.items.firstIndex { $0.id == item.id } ?? 0
                return
            }
            answers[item.question] = answer
        }
        onAnswer(answers)
    }
}

/// Las filas se aprietan un poco al pulsarlas.
private struct PressableRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.smooth(duration: 0.12), value: configuration.isPressed)
    }
}
