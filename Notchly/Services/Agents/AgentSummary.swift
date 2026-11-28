import Foundation

/// El último mensaje del agente, ordenado para que quepa en el notch: la primera frase como titular
/// y las viñetas como lista. Lo que no cabe en un espacio tan chico se descarta: títulos de
/// markdown, subtítulos en negrita, tablas, bloques de código y viñetas anidadas.
struct AgentSummary: Equatable, Sendable {
    struct Item: Equatable, Sendable {
        /// "•" o el número de la lista ("1.").
        let marker: String
        let text: String
    }

    /// El primer párrafo, si el mensaje no empieza con una lista.
    let lead: String?
    /// Las viñetas de primer nivel, en orden.
    let items: [Item]
    /// Otros párrafos, por si no hay viñetas.
    let paragraphs: [String]

    init?(_ text: String) {
        var lead: String?
        var items: [Item] = []
        var paragraphs: [String] = []
        var inCodeBlock = false

        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") {
                inCodeBlock.toggle()
                continue
            }
            guard !inCodeBlock, !line.isEmpty, !Self.isDecoration(line) else { continue }
            let indented = raw.first == " " || raw.first == "\t"

            if let (marker, body) = Self.listItem(line) {
                // Las viñetas anidadas son detalle: no caben.
                if !indented { items.append(Item(marker: marker, text: body)) }
            } else if lead == nil, items.isEmpty, paragraphs.isEmpty {
                lead = line
            } else if !indented {
                paragraphs.append(line)
            }
        }

        guard lead != nil || !items.isEmpty || !paragraphs.isEmpty else { return nil }
        self.lead = lead
        self.items = items
        self.paragraphs = paragraphs
    }

    /// Títulos (`# …`), subtítulos que son solo negrita (`**Qué cambió:**`), tablas y separadores.
    private static func isDecoration(_ line: String) -> Bool {
        if line.range(of: #"^#{1,6}\s"#, options: .regularExpression) != nil { return true }
        if line.hasPrefix("|") || line.range(of: #"^[-*_]{3,}$"#, options: .regularExpression) != nil { return true }
        return line.range(of: #"^\*\*[^*]+\*\*:?$"#, options: .regularExpression) != nil
    }

    /// `- texto`, `* texto`, `• texto` o `1. texto` → (marcador, texto).
    private static func listItem(_ line: String) -> (String, String)? {
        if let match = line.range(of: #"^[-*•]\s+"#, options: .regularExpression) {
            return ("•", String(line[match.upperBound...]))
        }
        if let match = line.range(of: #"^\d{1,2}[.)]\s+"#, options: .regularExpression) {
            let number = line[..<match.upperBound].trimmingCharacters(in: .whitespaces)
            return (number.replacingOccurrences(of: ")", with: "."), String(line[match.upperBound...]))
        }
        return nil
    }
}
