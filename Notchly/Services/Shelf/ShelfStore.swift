import AppKit
import os
import QuickLookThumbnailing
import SwiftUI

/// El shelf: lo que arrastras al notch se queda aquí hasta que lo saques o lo quites.
/// Se guarda en disco, así sigue ahí al reiniciar Notchly o la Mac.
/// Basado en el shelf de boring.notch (GPL-3.0), versión enfocada: archivos, links y textos,
/// miniaturas de Quick Look, arrastrar para sacar, abrir, mostrar en Finder y AirDrop.
@MainActor
@Observable
final class ShelfStore {
    private(set) var items: [ShelfItem] = []
    /// Miniaturas de Quick Look (la vista previa real: fotos, PDFs, videos…).
    private(set) var thumbnails: [UUID: NSImage] = [:]
    /// Estás arrastrando algo desde el shelf: si lo sueltas en el mismo notch no se duplica.
    var isDraggingOut = false

    private let log = Logger(subsystem: "com.notchly.Notchly", category: "Shelf")

    init() {
        load()
        removeMissingFiles()
    }

    var isEmpty: Bool { items.isEmpty }

    // MARK: - Agregar

    /// Lo que se soltó en el notch. Cada `NSItemProvider` puede traer un archivo, un link o un texto.
    func add(_ providers: [NSItemProvider]) {
        guard !isDraggingOut else { return }
        for provider in providers {
            if provider.canLoadObject(ofClass: URL.self) {
                _ = provider.loadObject(ofClass: URL.self) { [weak self] url, _ in
                    guard let url else { return }
                    Task { @MainActor in self?.add(url: url) }
                }
            } else if provider.canLoadObject(ofClass: String.self) {
                _ = provider.loadObject(ofClass: String.self) { [weak self] text, _ in
                    guard let text else { return }
                    Task { @MainActor in self?.add(text: text) }
                }
            }
        }
    }

    private func add(url: URL) {
        if url.isFileURL {
            // El mismo archivo no se agrega dos veces.
            guard !items.contains(where: { $0.fileURL?.standardizedFileURL == url.standardizedFileURL }),
                  let bookmark = ShelfItem.bookmark(for: url) else { return }
            insert(ShelfItem(kind: .file(bookmark: bookmark)))
        } else {
            guard !items.contains(where: { $0.kind == .link(url) }) else { return }
            insert(ShelfItem(kind: .link(url)))
        }
    }

    private func add(text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        // Un texto que es un link se guarda como link.
        if let url = URL(string: trimmed), let scheme = url.scheme, ["http", "https"].contains(scheme) {
            add(url: url)
            return
        }
        insert(ShelfItem(kind: .text(trimmed)))
    }

    private func insert(_ item: ShelfItem) {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { items.append(item) }
        save()
    }

    // MARK: - Quitar

    func remove(_ item: ShelfItem) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { items.removeAll { $0.id == item.id } }
        thumbnails[item.id] = nil
        save()
    }

    func removeAll() {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { items.removeAll() }
        thumbnails.removeAll()
        save()
    }

    /// Quita los archivos que ya no existen (borrados o en un disco desconectado) y actualiza los
    /// bookmarks viejos (macOS avisa cuando conviene regenerarlos).
    func removeMissingFiles() {
        var changed = false
        items = items.compactMap { item in
            guard case .file(let bookmark) = item.kind else { return item }
            let (url, isStale) = ShelfItem.resolve(bookmark)
            guard let url, FileManager.default.fileExists(atPath: url.path) else {
                changed = true
                return nil
            }
            if isStale, let fresh = ShelfItem.bookmark(for: url) {
                var updated = item
                updated.kind = .file(bookmark: fresh)
                changed = true
                return updated
            }
            return item
        }
        if changed { save() }
    }

    // MARK: - Acciones

    func open(_ item: ShelfItem) {
        switch item.kind {
        case .file, .link:
            if let url = item.shareableURL { NSWorkspace.shared.open(url) }
        case .text:
            copy(item)
        }
    }

    func revealInFinder(_ item: ShelfItem) {
        guard let url = item.fileURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func copy(_ item: ShelfItem) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        switch item.kind {
        case .file: if let url = item.fileURL { pasteboard.writeObjects([url as NSURL]) }
        case .link(let url): pasteboard.writeObjects([url as NSURL])
        case .text(let text): pasteboard.setString(text, forType: .string)
        }
    }

    func airDrop(_ items: [ShelfItem]) {
        airDrop(urls: items.compactMap(\.shareableURL))
    }

    /// Lo que se suelta sobre el botón de AirDrop se envía directo, sin guardarlo en el shelf.
    func airDrop(_ providers: [NSItemProvider]) {
        for provider in providers where provider.canLoadObject(ofClass: URL.self) {
            _ = provider.loadObject(ofClass: URL.self) { [weak self] url, _ in
                guard let url else { return }
                Task { @MainActor in self?.airDrop(urls: [url]) }
            }
        }
    }

    private func airDrop(urls: [URL]) {
        guard !urls.isEmpty, let service = NSSharingService(named: .sendViaAirDrop) else { return }
        // La ventana de AirDrop necesita que la app esté al frente.
        NSApp.activate()
        service.perform(withItems: urls)
    }

    // MARK: - Miniaturas

    func loadThumbnail(for item: ShelfItem) {
        guard thumbnails[item.id] == nil, let url = item.fileURL else { return }
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 64, height: 64),
                                                   scale: NSScreen.main?.backingScaleFactor ?? 2,
                                                   representationTypes: .all)
        request.iconMode = true
        let id = item.id
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] representation, _ in
            guard let cgImage = representation?.cgImage else { return }
            nonisolated(unsafe) let image = cgImage
            Task { @MainActor in
                self?.thumbnails[id] = NSImage(cgImage: image, size: .zero)
            }
        }
    }

    // MARK: - Disco

    private static let fileURL: URL? = {
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        else { return nil }
        let directory = support.appendingPathComponent("com.notchly.Notchly", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("shelf.json")
    }()

    private func load() {
        guard let url = Self.fileURL, let data = try? Data(contentsOf: url) else { return }
        do {
            items = try JSONDecoder().decode([ShelfItem].self, from: data)
        } catch {
            log.error("No se pudo leer el shelf: \(error.localizedDescription)")
        }
    }

    private func save() {
        guard let url = Self.fileURL else { return }
        do {
            try JSONEncoder().encode(items).write(to: url, options: .atomic)
        } catch {
            log.error("No se pudo guardar el shelf: \(error.localizedDescription)")
        }
    }
}
