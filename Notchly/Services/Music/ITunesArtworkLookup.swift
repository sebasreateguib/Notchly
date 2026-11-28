import CryptoKit
import Foundation
import ImageIO
import os
import UniformTypeIdentifiers

/// Busca la carátula en alta resolución en la búsqueda pública de iTunes (iTunes Search API).
///
/// macOS solo entrega la carátula a 600 × 600, que se ve borrosa a pantalla completa.
/// La búsqueda de iTunes es gratis, sin cuenta ni clave, y da la misma carátula hasta 3000 × 3000.
/// Apple pide no pasar de ~20 búsquedas por minuto: aquí hay como mucho 3 por álbum nuevo,
/// y los resultados se guardan en disco (las carátulas) y en memoria (los que no se encontraron).
///
/// Caché en disco: una carátula por álbum, en HEIC (~500 KB de promedio en vez de ~860 KB en JPEG),
/// con un tope de 200 MB (~400 álbumes). Al pasarlo se borran las que hace más tiempo no suenan.
///
/// Privacidad: le dice a Apple qué canción suena (título, artista y álbum), nada más.
/// Se puede apagar en el menú (`NotchSettings.hiResArtworkKey`).
actor ITunesArtworkLookup {
    struct Match: Sendable {
        let imageData: Data
        /// Página del álbum en music.apple.com (servirá para la carátula animada).
        let albumPage: URL?
    }

    /// Lado de la carátula que se pide. La pantalla bloqueada la muestra del alto de la pantalla
    /// (~1960 px en un MacBook Pro de 14"); 2000 alcanza sin bajar archivos de varios MB.
    private static let side = 2000

    private var notFound: Set<String> = []
    private let log = Logger(subsystem: "com.notchly.Notchly", category: "ITunesArtwork")

    /// Clave del álbum: la misma para todas las canciones de un disco.
    nonisolated static func key(artist: String, album: String?, title: String) -> String {
        normalize(artist) + "|" + normalize(album?.isEmpty == false ? album! : title)
    }

    func find(title: String, artist: String, album: String?) async -> Match? {
        let key = Self.key(artist: artist, album: album, title: title)
        if let cached = readCache(key) { return cached }
        guard !notFound.contains(key) else { return nil }

        // Primero la tienda de tu país y, si no está, la de Estados Unidos.
        var countries = ["US"]
        if let region = Locale.current.region?.identifier, region != "US" { countries.insert(region, at: 0) }

        for country in countries {
            guard let result = await search(title: title, artist: artist, album: album, country: country) else {
                continue
            }
            guard let data = await download(result.artwork) else { return nil }
            let match = Match(imageData: data, albumPage: result.albumPage)
            writeCache(key, match)
            return match
        }
        notFound.insert(key)
        return nil
    }

    // MARK: - Búsqueda

    private struct Response: Decodable {
        let results: [Item]
        struct Item: Decodable {
            let artistName: String?
            let collectionName: String?
            let trackName: String?
            let artworkUrl100: String?
            let collectionViewUrl: String?
        }
    }

    private func search(title: String, artist: String, album: String?, country: String)
        async -> (artwork: URL, albumPage: URL?)? {
        var components = URLComponents(string: "https://itunes.apple.com/search")!
        components.queryItems = [
            URLQueryItem(name: "term", value: "\(title) \(Self.mainArtist(artist))"),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "limit", value: "15"),
            URLQueryItem(name: "country", value: country),
        ]
        guard let url = components.url else { return nil }

        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            let items = try JSONDecoder().decode(Response.self, from: data).results
            guard let best = Self.bestMatch(items, title: title, artist: artist, album: album),
                  let small = best.artworkUrl100 else { return nil }
            // La URL trae el tamaño en el nombre ("…/100x100bb.jpg"): se cambia por el que queremos.
            let big = small.replacingOccurrences(of: #"\d+x\d+bb"#, with: "\(Self.side)x\(Self.side)bb",
                                                 options: .regularExpression)
            guard let artwork = URL(string: big) else { return nil }
            return (artwork, best.collectionViewUrl.flatMap(URL.init(string:)))
        } catch {
            log.debug("Búsqueda en iTunes falló: \(error.localizedDescription)")
            return nil
        }
    }

    private func download(_ url: URL) async -> Data? {
        guard let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }

    /// El artista tiene que coincidir siempre (si no, podría salir la carátula de otra canción con
    /// el mismo nombre). Entre esos, gana el que coincide en álbum y después en título.
    private static func bestMatch(_ items: [Response.Item], title: String, artist: String, album: String?)
        -> Response.Item? {
        let wantedArtist = normalize(mainArtist(artist))
        let wantedTitle = normalize(stripExtras(title))
        let wantedAlbum = album.map { normalize(stripExtras($0)) }

        var best: (item: Response.Item, score: Int)?
        for item in items {
            guard let name = item.artistName else { continue }
            let itemArtist = normalize(name)
            guard itemArtist.contains(wantedArtist) || wantedArtist.contains(itemArtist) else { continue }

            var score = 0
            if let wantedAlbum, let collection = item.collectionName {
                let itemAlbum = normalize(stripExtras(collection))
                if itemAlbum == wantedAlbum { score += 4 }
                else if itemAlbum.contains(wantedAlbum) || wantedAlbum.contains(itemAlbum) { score += 2 }
            }
            if let track = item.trackName, normalize(stripExtras(track)) == wantedTitle { score += 1 }
            if score > 0, score > (best?.score ?? 0) { best = (item, score) }
        }
        return best?.item
    }

    // MARK: - Texto

    /// Minúsculas, sin tildes y sin espacios repetidos.
    private static func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// Quita lo que cambia entre tiendas: "(Deluxe)", "[Explicit]", " - Single", " - EP".
    private static func stripExtras(_ text: String) -> String {
        text.replacingOccurrences(of: #"\s*[\(\[][^\)\]]*[\)\]]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+-\s+(Single|EP)$"#, with: "", options: [.regularExpression, .caseInsensitive])
    }

    /// "The Kid LAROI & Justin Bieber" → "The Kid LAROI".
    private static func mainArtist(_ artist: String) -> String {
        let separators = [" & ", ", ", " feat. ", " feat ", " ft. ", " x ", " with "]
        var main = artist
        for separator in separators {
            if let range = main.range(of: separator, options: .caseInsensitive) {
                main = String(main[..<range.lowerBound])
            }
        }
        return main
    }

    // MARK: - Caché en disco

    /// Tope de la caché. Al pasarlo se borran las carátulas que hace más tiempo no se usan.
    private static let cacheLimit = 200 * 1024 * 1024
    /// Calidad HEIC. Medido con 23 carátulas: 0.65 no se distingue del original ni ampliado al 100 %;
    /// 0.5 pesa la mitad pero ya borra el grano de las fotos.
    private static let heicQuality = 0.65

    private static let cacheDirectory: URL? = {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return nil
        }
        let directory = caches.appendingPathComponent("com.notchly.Notchly/Artwork", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }()

    /// Lo que ocupa la caché en disco (para Ajustes).
    nonisolated static func cacheSize() -> Int {
        guard let directory = cacheDirectory,
              let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey])
        else { return 0 }
        return files.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }

    /// Borra todas las carátulas guardadas (se vuelven a bajar cuando hagan falta).
    nonisolated static func clearCache() {
        guard let directory = cacheDirectory,
              let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        else { return }
        files.forEach { try? FileManager.default.removeItem(at: $0) }
    }

    private func cacheURLs(_ key: String) -> (image: URL, legacyImage: URL, page: URL)? {
        guard let directory = Self.cacheDirectory else { return nil }
        let name = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return (directory.appendingPathComponent(name + ".heic"),
                directory.appendingPathComponent(name + ".jpg"),  // versiones anteriores guardaban JPEG
                directory.appendingPathComponent(name + ".url"))
    }

    private func readCache(_ key: String) -> Match? {
        guard let urls = cacheURLs(key) else { return nil }
        let imageURL = FileManager.default.fileExists(atPath: urls.image.path) ? urls.image : urls.legacyImage
        guard let data = try? Data(contentsOf: imageURL) else { return nil }
        // Marca la carátula como usada ahora: las que se borran primero son las más viejas.
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: imageURL.path)
        let page = (try? String(contentsOf: urls.page, encoding: .utf8)).flatMap(URL.init(string:))
        return Match(imageData: data, albumPage: page)
    }

    private func writeCache(_ key: String, _ match: Match) {
        guard let urls = cacheURLs(key) else { return }
        let data = Self.heic(from: match.imageData) ?? match.imageData
        let url = data == match.imageData ? urls.legacyImage : urls.image
        try? data.write(to: url, options: .atomic)
        if let page = match.albumPage {
            try? page.absoluteString.write(to: urls.page, atomically: true, encoding: .utf8)
        }
        trimCache()
    }

    /// Convierte la carátula a HEIC. `nil` si no se puede (queda el JPEG original).
    private static func heic(from data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.heic.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImageFromSource(destination, source, 0, [
            kCGImageDestinationLossyCompressionQuality: heicQuality,
        ] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }

    /// Si la caché pasa el tope, borra las carátulas usadas hace más tiempo (con su .url).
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

        let images = entries.filter { $0.url.pathExtension != "url" }.sorted { $0.date < $1.date }
        for image in images where total > Self.cacheLimit {
            let page = image.url.deletingPathExtension().appendingPathExtension("url")
            try? FileManager.default.removeItem(at: image.url)
            total -= image.size
            if let pageEntry = entries.first(where: { $0.url == page }) {
                try? FileManager.default.removeItem(at: page)
                total -= pageEntry.size
            }
        }
        log.debug("Caché de carátulas recortada a \(total / 1024 / 1024) MB")
    }
}
