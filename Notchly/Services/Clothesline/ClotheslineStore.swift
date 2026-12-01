import AppKit
import Observation

// Adaptado de Tendedero (MIT), de Alejandro Buján: https://github.com/alejandrobujan/tendedero
// Copyright (c) 2026 Alejandro Buján. Licencia completa en ThirdPartyLicenses/Tendedero-MIT.txt.

/// Lo que cuelga del tendedero, del más viejo al más nuevo. Se recuerda entre sesiones.
@MainActor
@Observable
final class ClotheslineStore {
    private(set) var items: [ClotheslineItem] = []
    /// Si el tendedero está a la vista (bajado del menú).
    var isRevealed = false
    /// La tarjeta que se acaba de copiar, para mostrar "Copied" un momento.
    private(set) var copiedID: UUID?
    /// Las que se quitaron a mano y van cayendo. No se vacía: si saliera de aquí mientras la vista
    /// todavía se está yendo, la tarjeta volvería de un salto a su lugar.
    private(set) var fallingIDs: Set<UUID> = []
    /// Lo que tarda en caer una tarjeta.
    static let fallDuration: TimeInterval = 0.55
    /// Lo que ocupa cada tarjeta en la ventana (origen arriba a la izquierda): fuera de ahí, los
    /// clics pasan a las apps de abajo.
    @ObservationIgnored var hitRects: [UUID: CGRect] = [:]

    /// Las que caben en un hilo; las demás van a la pila.
    var columnCapacity = 6
    /// Si la pila está desplegada en más hilos.
    var isPileExpanded = false
    /// La clave de la pila en `hitRects`.
    static let pileID = UUID()

    /// Nunca cuelgan más de estas, aunque quepan.
    static let maxItems = 20

    /// Las que caben en todos los hilos (hasta `maxItems`); al colgar una más, la más vieja se descuelga.
    var capacity = maxItems {
        didSet { trimToCapacity() }
    }
    private static let savedKey = "clotheslineItems"

    init() {
        restore()
    }

    // MARK: - Colgar

    func hangScreenshot(_ url: URL) {
        guard !items.contains(where: { $0.url == url }) else { return }
        append(ClotheslineItem(url: url, kind: .screenshot, thumbnail: Self.thumbnail(url)))
    }

    /// Un texto copiado: si es una dirección web cuelga como link; si no, como nota.
    func hangText(_ text: String, notes: Bool, links: Bool) {
        let isLink = ClotheslineItem.webAddress(text) != nil
        guard isLink ? links : notes else { return }
        let text = isLink ? text.trimmingCharacters(in: .whitespacesAndNewlines) : text
        // Copiar dos veces lo mismo no lo cuelga dos veces: lo pasa al final.
        if let index = items.firstIndex(where: { $0.kind != .screenshot && $0.text == text }) {
            let existing = items.remove(at: index)
            items.append(existing)
            persist()
            return
        }
        guard let url = Self.writeNote(text) else { return }
        append(ClotheslineItem(url: url, kind: isLink ? .link : .note, text: text))
    }

    private func append(_ item: ClotheslineItem) {
        items.append(item)
        trimToCapacity()
    }

    private func trimToCapacity() {
        while items.count > max(1, capacity) {
            discard(items.removeFirst())
        }
        persist()
    }

    // MARK: - Acciones

    func copy(_ item: ClotheslineItem) {
        let entry = NSPasteboardItem()
        switch item.kind {
        case .screenshot:
            if let data = try? Data(contentsOf: item.url) {
                if item.url.pathExtension.lowercased() == "png" {
                    entry.setData(data, forType: .png)
                } else if let tiff = NSImage(data: data)?.tiffRepresentation {
                    entry.setData(tiff, forType: .tiff)
                }
            }
            entry.setString(item.url.absoluteString, forType: .fileURL)
        case .note:
            entry.setString(item.text, forType: .string)
        case .link:
            entry.setString(item.text, forType: .string)
            if let link = item.link { entry.setString(link.absoluteString, forType: .URL) }
        }
        entry.setData(Data(), forType: clotheslineSelfCopyType)
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([entry])

        copiedID = item.id
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.2))
            if self?.copiedID == item.id { self?.copiedID = nil }
        }
    }

    func open(_ item: ClotheslineItem) {
        NSWorkspace.shared.open(item.link ?? item.url)
    }

    func showInFinder(_ item: ClotheslineItem) {
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
    }

    /// Quitar a mano: la tarjeta se cae del hilo y después sale de la lista. Con "Reducir movimiento"
    /// sale sin caer.
    func drop(_ item: ClotheslineItem) {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return remove(item) }
        guard fallingIDs.insert(item.id).inserted else { return }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.fallDuration))
            self?.remove(item)
        }
    }

    func remove(_ item: ClotheslineItem) {
        items.removeAll { $0.id == item.id }
        hitRects[item.id] = nil
        discard(item)
        persist()
    }

    func removeAll() {
        let old = items
        items = []
        hitRects = [:]
        old.forEach(discard)
        persist()
    }

    /// Descuelga las capturas de una carpeta (p. ej. después de mandarlas a la Papelera).
    func removeScreenshots(in folder: URL) {
        items.removeAll { $0.kind == .screenshot && ClotheslineFolders.contains(folder, $0.url) }
        persist()
    }

    /// Descuelga todas las notas y los links (sus archivos ya se borraron desde Ajustes).
    func removeTexts() {
        let texts = items.filter { $0.kind != .screenshot }
        items.removeAll { $0.kind != .screenshot }
        texts.forEach { hitRects[$0.id] = nil }
        texts.forEach(discard)
        persist()
    }

    /// Las notas y los links son archivos de Notchly: se borran al descolgarlos. Las capturas son del
    /// usuario y se quedan donde están.
    private func discard(_ item: ClotheslineItem) {
        guard item.kind != .screenshot, ClotheslineFolders.contains(ClotheslineFolders.notes, item.url) else { return }
        try? FileManager.default.removeItem(at: item.url)
    }

    // MARK: - Archivos

    private static func writeNote(_ text: String) -> URL? {
        let fm = FileManager.default
        let folder = ClotheslineFolders.notes
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true,
                                attributes: [.posixPermissions: 0o700])
        let url = folder.appendingPathComponent("\(UUID().uuidString).txt")
        guard fm.createFile(atPath: url.path, contents: Data(text.utf8), attributes: [.posixPermissions: 0o600])
        else { return nil }
        return url
    }

    /// Basta con el doble del tamaño de la tarjeta, como en una pantalla Retina.
    static func thumbnail(_ url: URL, maxPixels: Int = 360) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width / 2, height: cg.height / 2))
    }

    // MARK: - Recordar

    private func persist() {
        let saved = items.map { ["path": $0.url.path, "kind": $0.kind.rawValue] }
        UserDefaults.standard.set(saved, forKey: Self.savedKey)
    }

    private func restore() {
        let saved = UserDefaults.standard.array(forKey: Self.savedKey) as? [[String: String]] ?? []
        items = saved.compactMap { entry in
            guard let path = entry["path"], let kind = entry["kind"].flatMap(ClotheslineItem.Kind.init),
                  FileManager.default.fileExists(atPath: path) else { return nil }
            let url = URL(fileURLWithPath: path)
            let date = (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date()
            switch kind {
            case .screenshot:
                return ClotheslineItem(url: url, kind: kind, thumbnail: Self.thumbnail(url), date: date)
            case .note, .link:
                guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
                return ClotheslineItem(url: url, kind: kind, text: text, date: date)
            }
        }
    }
}
