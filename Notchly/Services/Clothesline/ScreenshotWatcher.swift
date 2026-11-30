import Foundation

// Adaptado de Tendedero (MIT), de Alejandro Buján: https://github.com/alejandrobujan/tendedero
// Copyright (c) 2026 Alejandro Buján. Licencia completa en ThirdPartyLicenses/Tendedero-MIT.txt.

/// Vigila la carpeta donde macOS guarda las capturas y avisa de cada captura nueva cuando ya está
/// escrita entera. Lo que ya estaba en la carpeta al empezar no cuenta.
@MainActor
final class ScreenshotWatcher {
    nonisolated static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "heif", "tiff", "gif", "webp"]

    let folder: URL
    private let onNew: (URL) -> Void
    /// En el Escritorio hay de todo: ahí solo cuentan los archivos que macOS marcó como captura.
    private let onlyTaggedScreenshots: Bool
    private var source: DispatchSourceFileSystemObject?
    private var known: Set<String>?
    private var pending: DispatchWorkItem?
    private var listing = false
    private var missed = false
    /// Imágenes que aún se están escribiendo: el tamaño de la última vez y desde cuándo.
    private var unfinished: [URL: (size: Int, since: Date)] = [:]
    private var checkingUnfinished = false

    init(folder: URL, onNew: @escaping (URL) -> Void) {
        self.folder = folder
        self.onNew = onNew
        let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]
        onlyTaggedScreenshots = folder.standardizedFileURL == desktop.standardizedFileURL
    }

    /// La carpeta que usa macOS para las capturas: la de los ajustes, o el Escritorio.
    static func screenshotFolder() -> URL {
        let domain = "com.apple.screencapture" as CFString
        CFPreferencesAppSynchronize(domain)
        for key in ["location-screenshot", "location"] {
            if let path = CFPreferencesCopyAppValue(key as CFString, domain) as? String, !path.isEmpty {
                let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
                var isDir: ObjCBool = false
                if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue { return url }
            }
        }
        return FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]
    }

    func start() {
        guard source == nil else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let fd = open(folder.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.scheduleScan() }
        }
        source.setCancelHandler { close(fd) }
        source.resume()
        self.source = source
        refresh()
    }

    func stop() {
        pending?.cancel()
        pending = nil
        source?.cancel()
        source = nil
        unfinished = [:]
    }

    private func scheduleScan() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.refresh() }
        }
        pending = work
        // macOS escribe un archivo oculto y luego lo renombra: se le da un momento.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
    }

    /// Lee la carpeta fuera del hilo principal: puede ser el Escritorio, con muchos archivos.
    private func refresh() {
        guard !listing else {
            missed = true
            return
        }
        listing = true
        let folder = folder
        let tagged = onlyTaggedScreenshots
        Task.detached(priority: .userInitiated) {
            let files = Self.list(folder)
            let candidates = files.filter { Self.isCandidate($0, onlyTagged: tagged) }
            await MainActor.run { self.adopt(files, candidates) }
        }
    }

    private func adopt(_ files: [URL], _ candidates: [URL]) {
        listing = false
        guard source != nil else { return }
        // La primera lectura solo aprende lo que ya había.
        if let known {
            let fresh = candidates.filter { !known.contains($0.path) }
            if !fresh.isEmpty { report(fresh) }
        }
        known = Set(files.map(\.path))
        if missed {
            missed = false
            refresh()
        }
    }

    /// Avisa de lo que ya está entero y vuelve a mirar el resto cada medio segundo.
    private func report(_ urls: [URL]) {
        let previous = unfinished.mapValues(\.size)
        Task.detached(priority: .userInitiated) {
            let checked = urls.map { url -> (URL, Int?, Bool) in
                let size = Self.fileSize(url)
                return (url, size, size.map { Self.isWhole(url, size: $0, before: previous[url]) } ?? false)
            }
            await MainActor.run {
                guard self.source != nil else { return }
                for (url, size, whole) in checked {
                    let since = self.unfinished[url]?.since ?? Date()
                    if whole {
                        self.unfinished[url] = nil
                        self.onNew(url)
                    } else if let size, Date().timeIntervalSince(since) < 60 {
                        self.unfinished[url] = (size, since)
                    } else {
                        self.unfinished[url] = nil
                    }
                }
                self.checkUnfinishedLater()
            }
        }
    }

    private func checkUnfinishedLater() {
        guard !unfinished.isEmpty, !checkingUnfinished else { return }
        checkingUnfinished = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.checkingUnfinished = false
                guard self.source != nil, !self.unfinished.isEmpty else { return }
                self.report(Array(self.unfinished.keys))
            }
        }
    }

    // MARK: - Archivos (fuera del hilo principal)

    nonisolated private static func list(_ folder: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
    }

    nonisolated private static func isCandidate(_ url: URL, onlyTagged: Bool) -> Bool {
        guard imageExtensions.contains(url.pathExtension.lowercased()) else { return false }
        return onlyTagged ? isScreenCapture(url) : true
    }

    nonisolated private static func isScreenCapture(_ url: URL) -> Bool {
        url.withUnsafeFileSystemRepresentation { path in
            guard let path else { return false }
            return getxattr(path, "com.apple.metadata:kMDItemIsScreenCapture", nil, 0, 0, 0) >= 0
        }
    }

    nonisolated private static func fileSize(_ url: URL) -> Int? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int
    }

    /// Si la imagen está escrita hasta el final. PNG y JPEG dicen dónde terminan; para el resto,
    /// basta con que el tamaño no haya cambiado en medio segundo.
    nonisolated private static func isWhole(_ url: URL, size: Int, before: Int?) -> Bool {
        guard size > 0, let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        let tailLength = min(size, 32)
        try? handle.seek(toOffset: UInt64(size - tailLength))
        let tail = [UInt8]((try? handle.read(upToCount: tailLength)) ?? Data())
        switch url.pathExtension.lowercased() {
        case "png":
            // El bloque IEND y su checksum cierran todo PNG.
            return tail.count >= 12 && Array(tail.suffix(12)) == [0, 0, 0, 0, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82]
        case "jpg", "jpeg":
            return zip(tail, tail.dropFirst()).contains { $0 == 0xFF && $1 == 0xD9 }
        default:
            return before == size
        }
    }
}
