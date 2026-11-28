import AppKit

/// Algo guardado en el shelf: un archivo, un link o un texto.
///
/// Los archivos no se copian: se guarda un *bookmark* de macOS (una referencia que sigue al
/// archivo aunque lo muevas o le cambies el nombre), igual que boring.notch.
struct ShelfItem: Identifiable, Codable, Equatable, Sendable {
    enum Kind: Codable, Equatable, Sendable {
        case file(bookmark: Data)
        case link(URL)
        case text(String)
    }

    let id: UUID
    var kind: Kind
    let addedAt: Date

    init(kind: Kind) {
        id = UUID()
        self.kind = kind
        addedAt = Date()
    }

    /// Dónde está el archivo ahora (`nil` si no es un archivo o ya no existe).
    var fileURL: URL? {
        guard case .file(let bookmark) = kind, let url = Self.resolve(bookmark).url,
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    /// Lo que se comparte o se abre: el archivo o el link.
    var shareableURL: URL? {
        switch kind {
        case .file: fileURL
        case .link(let url): url
        case .text: nil
        }
    }

    var title: String {
        switch kind {
        case .file: fileURL?.lastPathComponent ?? "Archivo no encontrado"
        case .link(let url): url.host() ?? url.absoluteString
        case .text(let text): text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    /// Para arrastrarlo fuera del shelf.
    var itemProvider: NSItemProvider {
        switch kind {
        case .file:
            if let url = fileURL, let provider = NSItemProvider(contentsOf: url) { return provider }
            return NSItemProvider()
        case .link(let url):
            return NSItemProvider(object: url as NSURL)
        case .text(let text):
            return NSItemProvider(object: text as NSString)
        }
    }

    // MARK: - Bookmarks

    static func bookmark(for url: URL) -> Data? {
        try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    static func resolve(_ bookmark: Data) -> (url: URL?, isStale: Bool) {
        var isStale = false
        let url = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI], relativeTo: nil,
                           bookmarkDataIsStale: &isStale)
        return (url, isStale)
    }
}
