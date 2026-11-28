import CryptoKit
import Foundation
import os

/// Busca la carátula en alta resolución en la búsqueda pública de iTunes (iTunes Search API).
///
/// macOS solo entrega la carátula a 600 × 600, que se ve borrosa a pantalla completa.
/// La búsqueda de iTunes es gratis, sin cuenta ni clave, y da la misma carátula hasta 3000 × 3000.
/// Apple pide no pasar de ~20 búsquedas por minuto: aquí hay como mucho 3 por álbum nuevo,
/// y los resultados se guardan en disco (las carátulas) y en memoria (los que no se encontraron).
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
    private let log = Logger(subsystem: "com.notchy.Notchy", category: "ITunesArtwork")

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

    private static let cacheDirectory: URL? = {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return nil
        }
        let directory = caches.appendingPathComponent("com.notchy.Notchy/Artwork", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }()

    private func cacheURLs(_ key: String) -> (image: URL, page: URL)? {
        guard let directory = Self.cacheDirectory else { return nil }
        let name = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return (directory.appendingPathComponent(name + ".jpg"), directory.appendingPathComponent(name + ".url"))
    }

    private func readCache(_ key: String) -> Match? {
        guard let urls = cacheURLs(key), let data = try? Data(contentsOf: urls.image) else { return nil }
        let page = (try? String(contentsOf: urls.page, encoding: .utf8)).flatMap(URL.init(string:))
        return Match(imageData: data, albumPage: page)
    }

    private func writeCache(_ key: String, _ match: Match) {
        guard let urls = cacheURLs(key) else { return }
        try? match.imageData.write(to: urls.image, options: .atomic)
        if let page = match.albumPage {
            try? page.absoluteString.write(to: urls.page, atomically: true, encoding: .utf8)
        }
    }
}
