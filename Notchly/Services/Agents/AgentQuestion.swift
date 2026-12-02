import Foundation

/// Una pregunta que Claude Code te hace con la herramienta `AskUserQuestion` (de una a cuatro, cada
/// una con sus opciones). Se contesta desde el notch con `AgentSessionStore.answer(_:with:)`.
///
/// Llega por un `PreToolUse` que espera (`notchly-hook claude AskUserQuestion`, sin `async`): mientras
/// el helper espera, Claude Code todavía no muestra la pregunta en la terminal. Al contestar, el
/// helper le devuelve la herramienta ya respondida:
/// `{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"allow",
///   "updatedInput":{"questions":[…],"answers":{"¿Cuál?":"Redis"}}}}`.
/// "Terminal" no contesta nada: Claude Code pregunta en la terminal como siempre.
struct AgentQuestion: Identifiable, Sendable {
    struct Item: Sendable, Identifiable {
        struct Option: Sendable, Identifiable {
            let label: String
            let description: String?
            var id: String { label }
        }

        /// El texto completo: es la clave con la que Claude Code busca la respuesta.
        let question: String
        /// La etiqueta corta ("Cache", "Auth method").
        let header: String?
        let options: [Option]
        let multiSelect: Bool
        var id: String { question }
    }

    let id = UUID()
    let sessionID: String
    let items: [Item]
    /// El `tool_input` tal cual: `updatedInput` reemplaza la entrada entera, así que se devuelve completo.
    let input: [String: JSONValue]

    /// `nil` si el evento no trae preguntas que se puedan mostrar.
    init?(event: AgentEvent) {
        guard let input = event.toolInput, let questions = input["questions"]?.array else { return nil }
        let items = questions.compactMap { raw -> Item? in
            guard let question = raw["question"]?.string, !question.isEmpty else { return nil }
            let options = (raw["options"]?.array ?? []).compactMap { option -> Item.Option? in
                guard let label = option["label"]?.string, !label.isEmpty else { return nil }
                let description = option["description"]?.string.flatMap { $0.isEmpty ? nil : $0 }
                return Item.Option(label: label, description: description)
            }
            let multi: Bool = if case .bool(true) = raw["multiSelect"] { true } else { false }
            return Item(question: question, header: raw["header"]?.string, options: options, multiSelect: multi)
        }
        // Si alguna no se entiende, mejor que pregunte la terminal que contestar a medias.
        guard !items.isEmpty, items.count == questions.count else { return nil }
        sessionID = event.sessionID
        self.items = items
        self.input = input
    }

    /// Lo que se muestra en el detalle y en el aviso.
    var summary: String { items.first?.question ?? "Claude has a question" }

    /// Lo que el helper imprime para Claude Code. `answers`: pregunta → respuesta (una opción, varias
    /// unidas con ", ", o lo que escribiste). `nil`: nada (pregunta en la terminal).
    func response(_ answers: [String: String]?) -> Data? {
        guard let answers, items.allSatisfy({ answers[$0.question]?.isEmpty == false }) else { return nil }
        var updated = input
        updated["answers"] = .object(answers.mapValues(JSONValue.string))
        let output: [String: JSONValue] = [
            "hookSpecificOutput": .object([
                "hookEventName": .string("PreToolUse"),
                "permissionDecision": .string("allow"),
                "permissionDecisionReason": .string("Answered in Notchly"),
                "updatedInput": .object(updated),
            ]),
        ]
        return try? JSONEncoder().encode(output)
    }
}
