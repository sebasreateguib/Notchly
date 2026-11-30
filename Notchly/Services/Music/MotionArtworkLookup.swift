import CryptoKit
import Foundation
import os

/// Busca la carátula animada ("motion artwork") que Apple Music publica para algunos álbumes:
/// un video corto en loop (~30 s, cuadrado) que se ve detrás del reproductor de la pantalla bloqueada.
///
/// Cómo se encuentra (no hay API pública para esto):
/// 1. `ITunesArtworkLookup` ya da la página del álbum en music.apple.com.
/// 2. Esa página trae, dentro de su JSON, una lista HLS (`.m3u8`) en `motionDetailSquare`
///    (o `motionDetailTall`). Si el álbum no tiene carátula animada, esas claves no existen.
/// 3. De la lista maestra se elige la mejor variante SDR y se descarga su MP4. Cada variante es
///    un solo archivo fMP4, así que basta una descarga normal y se reproduce sin conexión.
///    (Reproducir el HLS directo no hace falta y depende de la red durante el loop.)
///
/// Es scraping: si Apple cambia el formato de la página, la carátula animada deja de salir y la
/// app sigue mostrando la estática, sin errores.
///
/// Caché en disco: un MP4 por álbum (~10-25 MB), con un tope de `cacheLimit` en bytes. Al pasarlo
/// se borran los que hace más tiempo no suenan. Los álbumes sin carátula animada se recuerdan
/// `noneTTL` para no volver a pedir su página en cada reproducción.
///
/// Privacidad: pide a Apple la página del álbum y el video. No manda nada más.
actor MotionArtworkLookup {
    enum Result: Sendable {
        case found(URL)
        /// El álbum no tiene carátula animada.
        case none
        /// Falló la red o cambió el formato: se puede reintentar.
        case failed
    }

    private enum Fetched {
        case saved
        case none
        case failed
    }

    private struct Variant {
        let url: URL
        let height: Int
        let bandwidth: Int
        let isHEVC: Bool
    }

    /// Tope de la caché en bytes.
    private static let cacheLimit = 300 * 1024 * 1024
    /// Cuánto se recuerda que un álbum no tiene carátula animada (Apple las va agregando).
    private static let noneTTL: TimeInterval = 14 * 24 * 3600
    /// Más de esto no se nota en una pantalla de portátil y solo pesa más.
    private static let maxHeight = 2160
    /// Entre las variantes de la misma resolución se toma la mejor que no pase de este bitrate.
    private static let bandwidthCeiling = 6_000_000
    /// La página de Apple Music responde distinto sin un navegador conocido.
    private static let userAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"

    private let log = Logger(subsystem: "com.notchly.Notchly", category: "MotionArtwork")
    /// Descargas en curso. Son independientes de quien las pidió: si saltas de canción a mitad de
    /// una, termina igual y queda en la caché para la próxima vez.
    private var inFlight: [String: Task<Result, Never>] = [:]

    /// `key` es la clave del álbum (`ITunesArtworkLookup.key`).
    func find(albumPage: URL, key: String) async -> Result {
        if let cached = cachedVideo(key) { return .found(cached) }
        if hasFreshNoneMarker(key) { return .none }
        if let running = inFlight[key] { return await running.value }

        let task = Task { await self.download(albumPage: albumPage, key: key) }
        inFlight[key] = task
        let result = await task.value
        inFlight[key] = nil
        return result
    }

    private func download(albumPage: URL, key: String) async -> Result {
        guard let urls = Self.cacheURLs(key) else { return .failed }
        switch await Self.fetch(albumPage: albumPage, destination: urls.video) {
        case .saved:
            trimCache(keeping: urls.video)
            log.debug("Motion artwork saved for \(key, privacy: .private)")
            return .found(urls.video)
        case .none:
            try? Data().write(to: urls.none, options: .atomic)
            return .none
        case .failed:
            return .failed
        }
    }

    // MARK: - Red

    nonisolated private static func fetch(albumPage: URL, destination: URL) async -> Fetched {
        // 1. La página del álbum: de ahí sale la lista HLS.
        var request = URLRequest(url: albumPage)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        guard let (pageData, pageResponse) = try? await URLSession.shared.data(for: request),
              (pageResponse as? HTTPURLResponse)?.statusCode == 200,
              let html = String(data: pageData, encoding: .utf8)
        else { return .failed }
        guard let masterURL = masterPlaylistURL(inAlbumPage: html) else { return .none }

        // 2. La lista maestra: elegir la variante.
        guard let (masterData, _) = try? await URLSession.shared.data(from: masterURL),
              let master = String(data: masterData, encoding: .utf8)
        else { return .failed }
        guard let variant = bestVariant(inMasterPlaylist: master, relativeTo: masterURL) else { return .failed }

        // 3. La lista de la variante: debe ser un solo archivo MP4 (fMP4 con byte-ranges).
        guard let (variantData, _) = try? await URLSession.shared.data(from: variant.url),
              let playlist = String(data: variantData, encoding: .utf8),
              let fileURL = singleFileURL(inVariantPlaylist: playlist, relativeTo: variant.url)
        else { return .failed }

        // 4. Descargar el archivo y recién entonces ponerlo en la caché (nunca queda uno a medias).
        guard let (temporary, response) = try? await URLSession.shared.download(from: fileURL),
              (response as? HTTPURLResponse)?.statusCode == 200
        else { return .failed }
        let size = (try? temporary.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size > 0 else { return .failed }
        do {
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: temporary, to: destination)
        } catch {
            return .failed
        }
        return .saved
    }

    // MARK: - Lectura de las listas

    /// La URL `.m3u8` que sigue a `"motionDetailSquare"` (o `"motionDetailTall"`) en el JSON de la página.
    /// Se mira solo hasta el siguiente `"motionDetail…"`: si una clave no trae video, no se toma el de la otra.
    nonisolated private static func masterPlaylistURL(inAlbumPage html: String) -> URL? {
        for marker in ["\"motionDetailSquare\"", "\"motionDetailTall\""] {
            guard let range = html.range(of: marker) else { continue }
            var section = html[range.upperBound...].prefix(1500)
            if let next = section.range(of: "\"motionDetail") {
                section = section[..<next.lowerBound]
            }
            if let found = section.range(of: #"https://[^"\\]+?\.m3u8"#, options: .regularExpression),
               let url = URL(string: String(section[found])) {
                return url
            }
        }
        return nil
    }

    /// La variante SDR de mayor resolución (hasta `maxHeight`). Si hay HEVC se prefiere (pesa menos
    /// a igual calidad); entre esas, la de mayor bitrate que no pase de `bandwidthCeiling`.
    nonisolated private static func bestVariant(inMasterPlaylist master: String, relativeTo base: URL) -> Variant? {
        let lines = master.components(separatedBy: .newlines)
        var variants: [Variant] = []
        for (index, line) in lines.enumerated() where line.hasPrefix("#EXT-X-STREAM-INF:") {
            // Los HDR (PQ, HLG) se ven mal en una pantalla SDR sin tone mapping.
            if let range = attribute("VIDEO-RANGE", in: line), range != "SDR" { continue }
            guard let heightText = firstMatch(#"RESOLUTION=\d+x(\d+)"#, in: line), let height = Int(heightText),
                  let bandwidthText = attribute("AVERAGE-BANDWIDTH", in: line) ?? attribute("BANDWIDTH", in: line),
                  let bandwidth = Int(bandwidthText),
                  let uri = lines[(index + 1)...].first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }),
                  let url = URL(string: uri.trimmingCharacters(in: .whitespaces), relativeTo: base)
            else { continue }
            let codecs = firstMatch(#"CODECS="([^"]+)""#, in: line) ?? ""
            variants.append(Variant(url: url, height: height, bandwidth: bandwidth,
                                    isHEVC: codecs.hasPrefix("hvc1") || codecs.hasPrefix("hev1")))
        }

        let usable = variants.filter { $0.height <= maxHeight }
        guard let bestHeight = usable.map(\.height).max() else { return nil }
        let sameHeight = usable.filter { $0.height == bestHeight }
        let hevc = sameHeight.filter(\.isHEVC)
        let pool = hevc.isEmpty ? sameHeight : hevc
        let affordable = pool.filter { $0.bandwidth <= bandwidthCeiling }
        return affordable.max { $0.bandwidth < $1.bandwidth } ?? pool.min { $0.bandwidth < $1.bandwidth }
    }

    /// La URL del MP4 si toda la variante vive en un solo archivo; `nil` si está partida en segmentos
    /// (entonces una descarga simple quedaría incompleta).
    nonisolated private static func singleFileURL(inVariantPlaylist playlist: String, relativeTo base: URL) -> URL? {
        let lines = playlist.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        guard let mapLine = lines.first(where: { $0.hasPrefix("#EXT-X-MAP:") }),
              let name = firstMatch(#"URI="([^"]+)""#, in: mapLine)
        else { return nil }
        let segmentFiles = Set(lines.filter { !$0.isEmpty && !$0.hasPrefix("#") })
        guard segmentFiles == [name] else { return nil }
        return URL(string: name, relativeTo: base)?.absoluteURL
    }

    /// Valor de un atributo de `#EXT-X-STREAM-INF` (el nombre va después del inicio o de una coma).
    nonisolated private static func attribute(_ name: String, in line: String) -> String? {
        firstMatch("[:,]\(name)=([^,]+)", in: line)
    }

    nonisolated private static func firstMatch(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text)
        else { return nil }
        return String(text[range])
    }

    // MARK: - Caché en disco

    private static let cacheDirectory: URL? = {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return nil
        }
        let directory = caches.appendingPathComponent("com.notchly.Notchly/MotionArtwork", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }()

    nonisolated private static func cacheURLs(_ key: String) -> (video: URL, none: URL)? {
        guard let directory = cacheDirectory else { return nil }
        let name = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return (directory.appendingPathComponent(name + ".mp4"), directory.appendingPathComponent(name + ".none"))
    }

    /// Lo que ocupa la caché en disco (para Ajustes).
    nonisolated static func cacheSize() -> Int {
        guard let directory = cacheDirectory,
              let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey])
        else { return 0 }
        return files.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }

    nonisolated static var cacheLimitBytes: Int { cacheLimit }

    /// Borra los videos guardados (se vuelven a bajar cuando hagan falta).
    nonisolated static func clearCache() {
        guard let directory = cacheDirectory,
              let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        else { return }
        files.forEach { try? FileManager.default.removeItem(at: $0) }
    }

    private func cachedVideo(_ key: String) -> URL? {
        guard let video = Self.cacheURLs(key)?.video, FileManager.default.fileExists(atPath: video.path) else {
            return nil
        }
        // Marca el video como usado ahora: los que se borran primero son los más viejos.
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: video.path)
        return video
    }

    private func hasFreshNoneMarker(_ key: String) -> Bool {
        guard let marker = Self.cacheURLs(key)?.none,
              let date = try? marker.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        else { return false }
        if Date().timeIntervalSince(date) < Self.noneTTL { return true }
        try? FileManager.default.removeItem(at: marker)
        return false
    }

    /// Si la caché pasa el tope, borra los videos usados hace más tiempo. El recién guardado no se toca.
    private func trimCache(keeping kept: URL) {
        guard let directory = Self.cacheDirectory,
              let files = try? FileManager.default.contentsOfDirectory(
                  at: directory, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey])
        else { return }

        struct Entry { let url: URL; let size: Int; let date: Date }
        let videos = files.filter { $0.pathExtension == "mp4" }.compactMap { url -> Entry? in
            guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            else { return nil }
            return Entry(url: url, size: values.fileSize ?? 0, date: values.contentModificationDate ?? .distantPast)
        }
        var total = videos.reduce(0) { $0 + $1.size }
        guard total > Self.cacheLimit else { return }

        for video in videos.sorted(by: { $0.date < $1.date }) where total > Self.cacheLimit && video.url != kept {
            try? FileManager.default.removeItem(at: video.url)
            total -= video.size
        }
        log.debug("Motion artwork cache trimmed to \(total / 1024 / 1024) MB")
    }
}
