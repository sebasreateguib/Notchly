import CryptoKit
import Foundation
import os

/// Una línea de la letra con su momento. `words` solo viene cuando la letra tiene tiempo por palabra.
struct LyricLine: Codable, Equatable, Sendable, Identifiable {
    struct Word: Codable, Equatable, Sendable {
        var text: String
        var start: TimeInterval
        var end: TimeInterval
    }

    var id: Int
    var start: TimeInterval
    var end: TimeInterval
    var text: String
    var words: [Word]?
}

/// Busca la letra sincronizada de la canción en LRCLIB (https://lrclib.net): gratis, sin cuenta ni
/// clave, y con letras de la comunidad. Muchas traen tiempo por palabra (el efecto de Apple Music).
///
/// - Se prefiere la letra con tiempo por palabra (`lyricsfile`) y, si no hay, la de tiempo por línea (LRC).
/// - Una letra sin tiempos no sirve (no puede seguir la canción), así que cuenta como "sin letra".
/// - La duración tiene que coincidir (±3 s): LRCLIB guarda varias ediciones de la misma canción y los
///   tiempos de otra edición (versión extendida, en vivo) se verían desfasados.
///
/// Caché en disco (una letra por canción, unos KB) con tope `cacheLimit`; las canciones sin letra
/// se recuerdan `noneTTL`.
///
/// Privacidad: le dice a lrclib.net qué canción suena (título, artista, álbum y duración).
actor LyricsLookup {
    enum Result: Sendable {
        case found([LyricLine])
        case none
        /// Falló la red: se puede reintentar.
        case failed
    }

    private static let cacheLimit = 20 * 1024 * 1024
    private static let noneTTL: TimeInterval = 7 * 24 * 3600
    /// Diferencia de duración que se acepta entre la canción y la letra.
    private static let durationTolerance: TimeInterval = 3
    private static let userAgent = "Notchly/0.1.0 (https://github.com/notchly)"

    private let log = Logger(subsystem: "com.notchly.Notchly", category: "Lyrics")

    func find(title: String, artist: String, album: String?, duration: TimeInterval?) async -> Result {
        let key = Self.key(title: title, artist: artist, album: album)
        if let cached = readCache(key) { return .found(cached) }
        if hasFreshNoneMarker(key) { return .none }

        switch await Self.fetch(title: title, artist: artist, album: album, duration: duration) {
        case .found(let lines):
            writeCache(key, lines)
            return .found(lines)
        case .none:
            if let marker = Self.cacheURLs(key)?.none { try? Data().write(to: marker, options: .atomic) }
            return .none
        case .failed:
            return .failed
        }
    }

    nonisolated static func key(title: String, artist: String, album: String?) -> String {
        "\(title)|\(artist)|\(album ?? "")"
    }

    // MARK: - Red

    private struct Item: Decodable {
        let trackName: String?
        let artistName: String?
        let duration: Double?
        let instrumental: Bool?
        let plainLyrics: String?
        let syncedLyrics: String?
        let lyricsfile: String?
        let hasWordSync: Bool?
    }

    private enum Fetch {
        case found([LyricLine])
        case none
        case failed
    }

    /// Respuesta de una petición: el objeto, que no existe (404) o que falló.
    private enum Response<T> {
        case ok(T)
        case notFound
        case failed
    }

    nonisolated private static func fetch(title: String, artist: String, album: String?,
                                          duration: TimeInterval?) async -> Fetch {
        let mainArtist = Self.mainArtist(artist)
        var networkFailed = false

        // 1. Búsqueda exacta, con álbum y duración. 2. Sin álbum (cambia entre ediciones).
        var attempts: [[URLQueryItem]] = []
        var base = [URLQueryItem(name: "track_name", value: title), URLQueryItem(name: "artist_name", value: mainArtist)]
        if let duration { base.append(URLQueryItem(name: "duration", value: String(Int(duration.rounded())))) }
        if let album, !album.isEmpty {
            attempts.append(base + [URLQueryItem(name: "album_name", value: album)])
        }
        attempts.append(base)

        for query in attempts {
            switch await request("get", query: query, as: Item.self) {
            case .ok(let item):
                if let outcome = outcome(of: item, duration: duration) { return outcome }
            case .notFound:
                continue
            case .failed:
                networkFailed = true
            }
        }

        // 3. Búsqueda abierta: elige entre las ediciones la que coincide en duración.
        let stripped = stripExtras(title)
        for name in (stripped == title ? [title] : [title, stripped]) {
            let query = [URLQueryItem(name: "track_name", value: name), URLQueryItem(name: "artist_name", value: mainArtist)]
            switch await request("search", query: query, as: [Item].self) {
            case .ok(let items):
                if let best = bestCandidate(items, duration: duration), let outcome = outcome(of: best, duration: duration) {
                    return outcome
                }
            case .notFound:
                continue
            case .failed:
                networkFailed = true
            }
        }
        return networkFailed ? .failed : .none
    }

    nonisolated private static func request<T: Decodable>(_ path: String, query: [URLQueryItem],
                                                          as type: T.Type) async -> Response<T> {
        var components = URLComponents(string: "https://lrclib.net/api/\(path)")!
        components.queryItems = query
        guard let url = components.url else { return .failed }
        var request = URLRequest(url: url)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let status = (response as? HTTPURLResponse)?.statusCode
        else { return .failed }
        if status == 404 { return .notFound }
        guard status == 200, let decoded = try? JSONDecoder().decode(T.self, from: data) else { return .failed }
        return .ok(decoded)
    }

    /// Con letra sincronizada y duración compatible: `.found`; instrumental: `.none`; si no sirve, `nil`
    /// (se sigue probando con el siguiente intento).
    nonisolated private static func outcome(of item: Item, duration: TimeInterval?) -> Fetch? {
        if item.instrumental == true { return Fetch.none }
        if let duration, let itemDuration = item.duration, abs(itemDuration - duration) > durationTolerance { return nil }
        if let file = item.lyricsfile, let lines = parseLyricsFile(file), !lines.isEmpty { return .found(lines) }
        if let synced = item.syncedLyrics, let lines = parseLRC(synced), !lines.isEmpty { return .found(lines) }
        return nil
    }

    /// Entre los resultados de la búsqueda: con letra sincronizada, la duración más cercana y, a igual
    /// duración, la que tiene tiempo por palabra.
    nonisolated private static func bestCandidate(_ items: [Item], duration: TimeInterval?) -> Item? {
        let synced = items.filter { ($0.syncedLyrics?.isEmpty == false) || ($0.lyricsfile?.isEmpty == false) }
        let compatible = duration == nil ? synced : synced.filter {
            guard let itemDuration = $0.duration else { return false }
            return abs(itemDuration - duration!) <= durationTolerance
        }
        return compatible.min { lhs, rhs in
            let l = abs((lhs.duration ?? 0) - (duration ?? lhs.duration ?? 0))
            let r = abs((rhs.duration ?? 0) - (duration ?? rhs.duration ?? 0))
            if l != r { return l < r }
            return (lhs.hasWordSync ?? false) && !(rhs.hasWordSync ?? false)
        }
    }

    // MARK: - Lectura de los formatos

    /// LRC: `[mm:ss.xx] texto` (a veces varios tiempos seguidos). Las etiquetas (`[ar:…]`) y las líneas
    /// vacías (pausas instrumentales) no cuentan.
    nonisolated static func parseLRC(_ text: String) -> [LyricLine]? {
        guard let regex = try? NSRegularExpression(pattern: #"\[(\d+):(\d+(?:\.\d+)?)\]"#) else { return nil }
        var entries: [(time: TimeInterval, text: String)] = []
        for raw in text.components(separatedBy: .newlines) {
            let line = raw as NSString
            let matches = regex.matches(in: raw, range: NSRange(location: 0, length: line.length))
            guard let last = matches.last else { continue }
            let lyric = line.substring(from: last.range.upperBound).trimmingCharacters(in: .whitespaces)
            guard !lyric.isEmpty else { continue }
            for match in matches {
                guard let minutes = Double(line.substring(with: match.range(at: 1))),
                      let seconds = Double(line.substring(with: match.range(at: 2))) else { continue }
                entries.append((minutes * 60 + seconds, lyric))
            }
        }
        entries.sort { $0.time < $1.time }
        guard !entries.isEmpty else { return nil }
        return entries.enumerated().map { index, entry in
            let end = index + 1 < entries.count ? entries[index + 1].time : entry.time + 5
            return LyricLine(id: index, start: entry.time, end: end, text: entry.text, words: nil)
        }
    }

    /// `lyricsfile` de LRCLIB: un YAML con `lines`, cada una con `text`, `start_ms`, `end_ms` y, si hay
    /// tiempo por palabra, `words` (cada una con `text` y `start_ms`). Solo se lee esa forma, sin un
    /// parser de YAML completo.
    nonisolated static func parseLyricsFile(_ yaml: String) -> [LyricLine]? {
        struct RawWord { var text = ""; var start: Int? }
        struct RawLine { var text = ""; var start: Int?; var end: Int?; var words: [RawWord] = [] }

        var lines: [RawLine] = []
        var inLines = false
        var inWords = false

        for raw in yaml.components(separatedBy: "\n") {
            if raw.hasPrefix("lines:") { inLines = true; continue }
            guard inLines else { continue }
            if let first = raw.first, first != " ", first != "-" { break }  // otra sección (p. ej. `plain:`)

            if raw.hasPrefix("- text:") {
                lines.append(RawLine(text: scalar(String(raw.dropFirst("- text:".count)))))
                inWords = false
            } else if raw.hasPrefix("  start_ms:"), !lines.isEmpty {
                lines[lines.count - 1].start = Int(raw.dropFirst("  start_ms:".count).trimmingCharacters(in: .whitespaces))
            } else if raw.hasPrefix("  end_ms:"), !lines.isEmpty {
                lines[lines.count - 1].end = Int(raw.dropFirst("  end_ms:".count).trimmingCharacters(in: .whitespaces))
            } else if raw.hasPrefix("  words:") {
                inWords = true
            } else if inWords, raw.hasPrefix("  - text:"), !lines.isEmpty {
                lines[lines.count - 1].words.append(RawWord(text: scalar(String(raw.dropFirst("  - text:".count)))))
            } else if inWords, raw.hasPrefix("    start_ms:"), !lines.isEmpty, !lines[lines.count - 1].words.isEmpty {
                let value = Int(raw.dropFirst("    start_ms:".count).trimmingCharacters(in: .whitespaces))
                lines[lines.count - 1].words[lines[lines.count - 1].words.count - 1].start = value
            }
        }

        var result: [LyricLine] = []
        for raw in lines {
            let text = raw.text.trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty, let startMs = raw.start else { continue }
            let start = Double(startMs) / 1000
            // Si no hay fin, dura hasta la siguiente (se corrige abajo).
            let end = raw.end.map { Double($0) / 1000 } ?? start + 5

            var words: [LyricLine.Word]?
            let timed = raw.words.filter { $0.start != nil && !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }
            // Las palabras tienen que reconstruir la línea; si no, se descartan y queda el tiempo por línea.
            if !timed.isEmpty, timed.count == raw.words.count,
               timed.map(\.text).joined().trimmingCharacters(in: .whitespaces) == text {
                words = timed.enumerated().map { index, word in
                    let wordStart = Double(word.start!) / 1000
                    let wordEnd = index + 1 < timed.count ? Double(timed[index + 1].start!) / 1000 : end
                    return LyricLine.Word(text: word.text, start: wordStart, end: max(wordEnd, wordStart + 0.05))
                }
            }
            result.append(LyricLine(id: result.count, start: start, end: end, text: text, words: words))
        }
        guard !result.isEmpty else { return nil }
        result.sort { $0.start < $1.start }
        for index in result.indices { result[index].id = index }
        return result
    }

    /// Un valor YAML: sin comillas, entre comillas simples (`''` es una comilla) o dobles (con escapes).
    nonisolated private static func scalar(_ raw: String) -> String {
        var value = raw
        if value.hasPrefix(" ") { value.removeFirst() }  // el espacio después de los dos puntos
        guard let first = value.first else { return "" }
        if first == "'", value.count >= 2, value.last == "'" {
            return String(value.dropFirst().dropLast()).replacingOccurrences(of: "''", with: "'")
        }
        if first == "\"", value.count >= 2, value.last == "\"" {
            return String(value.dropFirst().dropLast())
                .replacingOccurrences(of: "\\\"", with: "\"")
                .replacingOccurrences(of: "\\n", with: "\n")
                .replacingOccurrences(of: "\\\\", with: "\\")
        }
        return value
    }

    // MARK: - Texto

    /// "The Kid LAROI & Justin Bieber" → "The Kid LAROI".
    nonisolated private static func mainArtist(_ artist: String) -> String {
        var main = artist
        for separator in [" & ", ", ", " feat. ", " feat ", " ft. ", " x ", " with "] {
            if let range = main.range(of: separator, options: .caseInsensitive) {
                main = String(main[..<range.lowerBound])
            }
        }
        return main
    }

    /// Quita lo que cambia entre ediciones: "(feat. X)", "[Explicit]", " - Remastered 2011".
    nonisolated private static func stripExtras(_ text: String) -> String {
        text.replacingOccurrences(of: #"\s*[\(\[][^\)\]]*[\)\]]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+-\s+.*$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    // MARK: - Caché en disco

    private static let cacheDirectory: URL? = {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return nil
        }
        let directory = caches.appendingPathComponent("com.notchly.Notchly/Lyrics", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }()

    nonisolated private static func cacheURLs(_ key: String) -> (lyrics: URL, none: URL)? {
        guard let directory = cacheDirectory else { return nil }
        let name = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return (directory.appendingPathComponent(name + ".json"), directory.appendingPathComponent(name + ".none"))
    }

    /// Borra las letras guardadas (se vuelven a bajar cuando hagan falta).
    nonisolated static func clearCache() {
        guard let directory = cacheDirectory,
              let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        else { return }
        files.forEach { try? FileManager.default.removeItem(at: $0) }
    }

    private func readCache(_ key: String) -> [LyricLine]? {
        guard let url = Self.cacheURLs(key)?.lyrics,
              let data = try? Data(contentsOf: url),
              let lines = try? JSONDecoder().decode([LyricLine].self, from: data), !lines.isEmpty
        else { return nil }
        // Marca la letra como usada ahora: las que se borran primero son las más viejas.
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
        return lines
    }

    private func writeCache(_ key: String, _ lines: [LyricLine]) {
        guard let url = Self.cacheURLs(key)?.lyrics, let data = try? JSONEncoder().encode(lines) else { return }
        try? data.write(to: url, options: .atomic)
        trimCache()
    }

    private func hasFreshNoneMarker(_ key: String) -> Bool {
        guard let marker = Self.cacheURLs(key)?.none,
              let date = try? marker.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        else { return false }
        if Date().timeIntervalSince(date) < Self.noneTTL { return true }
        try? FileManager.default.removeItem(at: marker)
        return false
    }

    /// Si la caché pasa el tope, borra las letras usadas hace más tiempo.
    private func trimCache() {
        guard let directory = Self.cacheDirectory,
              let files = try? FileManager.default.contentsOfDirectory(
                  at: directory, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey])
        else { return }

        struct Entry { let url: URL; let size: Int; let date: Date }
        let entries = files.compactMap { url -> Entry? in
            guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            else { return nil }
            return Entry(url: url, size: values.fileSize ?? 0, date: values.contentModificationDate ?? .distantPast)
        }
        var total = entries.reduce(0) { $0 + $1.size }
        guard total > Self.cacheLimit else { return }
        for entry in entries.filter({ $0.url.pathExtension == "json" }).sorted(by: { $0.date < $1.date })
        where total > Self.cacheLimit {
            try? FileManager.default.removeItem(at: entry.url)
            total -= entry.size
        }
        log.debug("Lyrics cache trimmed to \(total / 1024) KB")
    }
}
