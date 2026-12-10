import AppKit

// Adaptado de Tendedero (MIT), de Alejandro Buján: https://github.com/alejandrobujan/tendedero
// Copyright (c) 2026 Alejandro Buján. Licencia completa en ThirdPartyLicenses/Tendedero-MIT.txt.

/// Algo colgado en el tendedero: una captura de pantalla, un texto copiado (una nota) o un link
/// copiado. Las capturas se quedan donde las guardó macOS; las notas y los links se guardan como
/// .txt en la carpeta de Notchly (ver `ClotheslineFolders`).
struct ClotheslineItem: Identifiable, Equatable {
    enum Kind: String, Codable {
        case screenshot, note, link
    }

    let id = UUID()
    let url: URL
    let kind: Kind
    /// Cada tarjeta cuelga un poco torcida, como en un tendedero de verdad.
    let tilt = Double.random(in: -2.5...2.5)
    /// La miniatura de la captura.
    var thumbnail: NSImage?
    /// El texto de la nota o el link.
    var text = ""
    /// Cuándo se colgó (al volver a abrir Notchly, la fecha del archivo).
    var date = Date()

    /// Primera línea de la nota: el título.
    var title: String {
        text.split(separator: "\n", omittingEmptySubsequences: true).first
            .map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
    }

    /// El resto de la nota, sin el título.
    var body: String {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: true)
        return lines.dropFirst().joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var link: URL? { kind == .link ? Self.webAddress(text) : nil }

    /// Varias líneas con sangría, que terminan como código o llenas de símbolos que la prosa casi no usa.
    var looksLikeCode: Bool {
        let lines = text.split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard lines.count >= 2 else { return false }
        let codeLike = lines.filter { line in
            line.hasPrefix("  ") || line.hasPrefix("\t")
                || [";", "{", "}", ")", "=>", "->"].contains { line.trimmingCharacters(in: .whitespaces).hasSuffix($0) }
                || line.filter({ "{}[]();=<>$#_".contains($0) }).count * 8 > line.count
        }
        return codeLike.count * 2 >= lines.count
    }

    static func == (a: ClotheslineItem, b: ClotheslineItem) -> Bool {
        a.id == b.id && a.thumbnail === b.thumbnail && a.text == b.text
    }

    /// Un texto que es una dirección web y nada más (http o https).
    static func webAddress(_ text: String) -> URL? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(where: \.isWhitespace),
              let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue),
              let match = detector.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)),
              match.range.length == (text as NSString).length,
              let url = match.url, ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        return url
    }
}

/// El color del tendedero: el de macOS, o siempre claro u oscuro.
enum ClotheslineAppearance: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }
    var name: String { rawValue.capitalized }

    /// `nil` deja que la ventana siga la apariencia de macOS.
    var nsAppearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

/// Cómo cuelga el tendedero (Ajustes → Clothesline → Style).
enum ClotheslineStyle: String, CaseIterable, Identifiable {
    /// Un cable de acero vertical junto al borde derecho, con las piezas enmarcadas: una galería.
    case wire
    /// Como Tendedero: una cuerda de borde a borde bajo la barra de menús, con las piezas en marcos
    /// de cristal y pinzas de aluminio. Baja al descansar el puntero junto al notch.
    case rope

    var id: String { rawValue }
    var name: String {
        switch self {
        case .wire: "Steel Wire"
        case .rope: "Tendedero"
        }
    }
}

/// Carpetas de Notchly para el tendedero, en Application Support.
enum ClotheslineFolders {
    private static let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("com.notchly.Notchly", isDirectory: true)

    /// Donde macOS guarda las capturas con "Keep screenshots off the Desktop" (ver ScreenshotInbox).
    static let screenshots = base.appendingPathComponent("Screenshots", isDirectory: true)
    /// Las notas y los links copiados.
    static let notes = base.appendingPathComponent("Clothesline Notes", isDirectory: true)

    /// Los archivos de las notas y links que hay guardados.
    static func noteFiles() -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: notes, includingPropertiesForKeys: nil))?
            .filter { $0.pathExtension == "txt" } ?? []
    }

    static func contains(_ folder: URL, _ url: URL) -> Bool {
        url.deletingLastPathComponent().standardizedFileURL.path == folder.standardizedFileURL.path
    }
}

/// Lo que copia el propio tendedero lleva esta marca, para no volver a colgarlo.
let clotheslineSelfCopyType = NSPasteboard.PasteboardType("com.notchly.Notchly.ClotheslineCopy")
