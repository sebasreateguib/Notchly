import AppKit
import CoreImage
import SwiftUI

/// Estado de la música para la UI: qué suena, carátula, color de acento y controles.
@MainActor
@Observable
final class MusicService {
    private(set) var nowPlaying: NowPlaying?
    private(set) var artwork: NSImage?
    /// Color tomado de la carátula, para teñir el visualizador.
    private(set) var accentColor: Color = .white
    /// Si las alas del notch deben mostrar la música. Se mantiene unos segundos tras pausar,
    /// para que no desaparezca de golpe si pausas un momento.
    private(set) var showsLiveActivity = false

    /// `false` si el adaptador no está en la app (por ejemplo, falta el submódulo).
    let isAvailable: Bool

    /// Página del álbum en music.apple.com, si la búsqueda de iTunes lo encontró.
    private(set) var albumPageURL: URL?

    /// Video en loop del álbum (carátula animada), ya descargado. `nil` si el álbum no tiene uno
    /// o todavía no llegó. Lo usa la pantalla bloqueada.
    private(set) var motionArtworkURL: URL?

    /// Letra sincronizada de la canción (vacía si no hay o todavía no llegó). La usa la pantalla bloqueada.
    private(set) var lyrics: [LyricLine] = []
    /// Todavía no se sabe si esta canción tiene letra. La pantalla bloqueada espera antes de recentrar.
    private(set) var isSearchingLyrics = false

    private let provider: NowPlayingProvider?
    private var artworkHash: Int?

    private let lyricsLookup = LyricsLookup()
    private var lyricsTask: Task<Void, Never>?
    /// Canción cuya letra se está buscando o ya se encontró.
    private var lyricsKey: String?

    /// Busca y descarga la carátula animada en cuanto se sabe la página del álbum, para que ya esté
    /// lista cuando la Mac se bloquee.
    private let motionLookup = MotionArtworkLookup()
    private var motionTask: Task<Void, Never>?

    /// Carátula en alta resolución (ver ITunesArtworkLookup). La de macOS (600 × 600) se muestra
    /// al instante y se reemplaza cuando llega la grande.
    private let artworkLookup = ITunesArtworkLookup()
    private var lookupTask: Task<Void, Never>?
    /// Álbum que se está buscando o que ya se encontró.
    private var lookupKey: String?
    /// Álbum cuya carátula grande se está mostrando ahora.
    private var hiResKey: String?
    /// Buscando la carátula grande de un álbum nuevo: la de macOS todavía no se muestra.
    private var isWaitingForHiRes = false
    /// La última carátula que mandó macOS, para usarla si la grande falla.
    private var systemArtworkData: Data?
    private var fallbackTask: Task<Void, Never>?
    /// Cuánto se espera la carátula grande antes de mostrar la de macOS.
    private static let hiResTimeout: Duration = .seconds(2.5)
    private var hideTask: Task<Void, Never>?

    /// Cuánto sigue visible la actividad después de pausar.
    private static let pausedGrace: Duration = .seconds(5)

    init(provider: NowPlayingProvider? = MediaRemoteAdapterProvider()) {
        self.provider = provider
        isAvailable = provider != nil
        provider?.onUpdate = { [weak self] in self?.update($0) }
    }

    func start() { provider?.start() }
    func stop() { provider?.stop() }

    // MARK: - Controles

    func togglePlayPause() {
        guard var current = nowPlaying else { return }
        // Respuesta inmediata en la UI; el adaptador confirma después.
        current.elapsed = current.elapsed(at: Date())
        current.timestamp = Date()
        current.isPlaying.toggle()
        update(current)
        provider?.send(.togglePlayPause)
    }

    func next() { provider?.send(.nextTrack) }
    func previous() { provider?.send(.previousTrack) }

    func seek(to position: TimeInterval) {
        guard var current = nowPlaying else { return }
        current.elapsed = position
        current.timestamp = Date()
        update(current)
        provider?.seek(to: position)
    }

    /// Aleatorio: apagado ↔ por canciones.
    func toggleShuffle() {
        guard var current = nowPlaying else { return }
        let mode: ShuffleMode = (current.shuffleMode?.isOn ?? false) ? .off : .tracks
        current.shuffleMode = mode
        update(current)
        provider?.setShuffle(mode)
    }

    /// Repetir: apagado → todo → la canción en loop → apagado.
    func cycleRepeat() {
        guard var current = nowPlaying else { return }
        let mode = (current.repeatMode ?? .off).next
        current.repeatMode = mode
        update(current)
        provider?.setRepeat(mode)
    }

    /// Abre la app que está reproduciendo.
    func openSourceApp() {
        guard let bundle = nowPlaying?.bundleIdentifier,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    var sourceAppIcon: NSImage? {
        guard let bundle = nowPlaying?.bundleIdentifier,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
    }

    // MARK: - Privado

    private func update(_ new: NowPlaying?) {
        // Solo Apple Music y Spotify: un video del navegador cuenta como que no suena nada.
        let new = new.flatMap { $0.isFromMusicApp ? $0 : nil }
        nowPlaying = new
        updateHiResArtwork(for: new)
        updateLyrics(for: new)
        updateArtwork(new?.artworkData)
        updateLiveActivity()
    }

    private func updateArtwork(_ data: Data?) {
        let hash = data?.hashValue
        guard hash != artworkHash else { return }
        artworkHash = hash
        systemArtworkData = data
        // Mientras se espera la grande, la chica no se muestra (ver updateHiResArtwork).
        guard !isWaitingForHiRes else { return }
        // Si ya está la carátula grande de este álbum, la chica no la pisa
        // (a veces macOS manda la carátula un momento después que el título).
        guard hiResKey == nil || hiResKey != lookupKey else { return }
        showSystemArtwork()
    }

    private func setArtwork(_ image: NSImage?) {
        artwork = image
        accentColor = image.flatMap(Self.accentColor(of:)) ?? .white
    }

    /// La carátula que da macOS (600 × 600).
    private func showSystemArtwork() {
        setArtwork(systemArtworkData.flatMap(NSImage.init(data:)))
    }

    /// Deja de esperar la grande y muestra la de macOS (si la grande llega después, igual la reemplaza).
    private func stopWaitingForHiRes() {
        guard isWaitingForHiRes else { return }
        isWaitingForHiRes = false
        showSystemArtwork()
    }

    /// Cuando cambia el álbum, primero intenta la carátula grande. La de macOS (600 × 600) solo se
    /// muestra si la búsqueda falla o tarda más de `hiResTimeout`. Mientras tanto se queda la
    /// carátula anterior. Los álbumes que ya se buscaron salen del disco al instante.
    private func updateHiResArtwork(for nowPlaying: NowPlaying?) {
        guard NotchSettings.hiResArtwork,
              let nowPlaying, let artist = nowPlaying.artist, !artist.isEmpty,
              // Los videos del navegador no traen álbum: ahí la búsqueda podría equivocarse.
              let album = nowPlaying.album, !album.isEmpty
        else {
            lookupTask?.cancel()
            fallbackTask?.cancel()
            lookupKey = nil
            hiResKey = nil
            albumPageURL = nil
            resetMotionArtwork()
            stopWaitingForHiRes()
            return
        }

        let key = ITunesArtworkLookup.key(artist: artist, album: album, title: nowPlaying.title)
        guard key != lookupKey else { return }
        lookupKey = key
        hiResKey = nil
        albumPageURL = nil
        resetMotionArtwork()
        isWaitingForHiRes = true
        lookupTask?.cancel()
        fallbackTask?.cancel()

        let title = nowPlaying.title
        lookupTask = Task { [artworkLookup] in
            let match = await artworkLookup.find(title: title, artist: artist, album: album)
            guard !Task.isCancelled, self.lookupKey == key else { return }
            guard let match, let image = NSImage(data: match.imageData) else {
                self.stopWaitingForHiRes()  // no está en iTunes: queda la de macOS
                return
            }
            self.fallbackTask?.cancel()
            self.isWaitingForHiRes = false
            self.hiResKey = key
            self.albumPageURL = match.albumPage
            withAnimation(.smooth(duration: 0.4)) { self.setArtwork(image) }
            self.startMotionLookup(albumPage: match.albumPage, key: key)
        }
        fallbackTask = Task {
            try? await Task.sleep(for: Self.hiResTimeout)
            guard !Task.isCancelled, self.lookupKey == key else { return }
            self.stopWaitingForHiRes()  // internet lento: la de macOS mientras sigue buscando
        }
    }

    /// Busca la letra al cambiar de canción. Solo si la pantalla bloqueada y las letras están activadas
    /// (si no, no se le dice a nadie qué suena). Si falla la red reintenta a los 8, 16 y 32 s.
    private func updateLyrics(for nowPlaying: NowPlaying?) {
        guard NotchSettings.lockScreenLyrics, NotchSettings.lockScreenPlayer,
              let nowPlaying, !nowPlaying.title.isEmpty,
              let artist = nowPlaying.artist, !artist.isEmpty
        else {
            if lyricsKey != nil || !lyrics.isEmpty {
                lyricsTask?.cancel()
                lyricsKey = nil
                lyrics = []
                isSearchingLyrics = false
            }
            return
        }

        let key = nowPlaying.trackID
        guard key != lyricsKey else { return }
        lyricsKey = key
        lyrics = []
        isSearchingLyrics = true
        lyricsTask?.cancel()

        let title = nowPlaying.title
        let album = nowPlaying.album
        let duration = nowPlaying.duration
        lyricsTask = Task { [lyricsLookup] in
            var delay = 8.0
            for _ in 0..<4 {
                let result = await lyricsLookup.find(title: title, artist: artist, album: album, duration: duration)
                guard !Task.isCancelled, self.lyricsKey == key else { return }
                switch result {
                case .found(let lines):
                    self.lyrics = lines
                    self.isSearchingLyrics = false
                    return
                case .none:
                    self.isSearchingLyrics = false
                    return
                case .failed:
                    // Los reintentos tardan: mientras tanto se muestra como una canción sin letra.
                    self.isSearchingLyrics = false
                    guard (try? await Task.sleep(for: .seconds(delay))) != nil else { return }
                    delay *= 2
                }
            }
        }
    }

    private func resetMotionArtwork() {
        motionTask?.cancel()
        motionTask = nil
        motionArtworkURL = nil
    }

    /// Solo si la pantalla bloqueada está activada (si no, bajaría videos que nadie va a ver).
    /// Si falla la red reintenta a los 8, 16 y 32 s mientras siga sonando el mismo álbum.
    private func startMotionLookup(albumPage: URL?, key: String) {
        motionTask?.cancel()
        guard NotchSettings.motionArtwork, NotchSettings.lockScreenPlayer, let albumPage else { return }
        motionTask = Task { [motionLookup] in
            var delay = 8.0
            for _ in 0..<4 {
                let result = await motionLookup.find(albumPage: albumPage, key: key)
                guard !Task.isCancelled, self.lookupKey == key else { return }
                switch result {
                case .found(let url):
                    self.motionArtworkURL = url
                    return
                case .none:
                    return
                case .failed:
                    guard (try? await Task.sleep(for: .seconds(delay))) != nil else { return }
                    delay *= 2
                }
            }
        }
    }

    private func updateLiveActivity() {
        hideTask?.cancel()
        if nowPlaying?.isPlaying == true {
            showsLiveActivity = true
        } else if nowPlaying == nil {
            showsLiveActivity = false
        } else if showsLiveActivity {
            hideTask = Task {
                try? await Task.sleep(for: Self.pausedGrace)
                guard !Task.isCancelled else { return }
                self.showsLiveActivity = false
            }
        }
    }

    /// Color promedio de la carátula, apagado como en Apple Music: poca saturación y brillo medio,
    /// para que se lea sobre negro sin gritar.
    private static func accentColor(of image: NSImage) -> Color? {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let input = CIImage(cgImage: cgImage)
        guard let filter = CIFilter(name: "CIAreaAverage", parameters: [
            kCIInputImageKey: input,
            kCIInputExtentKey: CIVector(cgRect: input.extent),
        ]), let output = filter.outputImage else { return nil }

        var pixel = [UInt8](repeating: 0, count: 4)
        CIContext(options: [.workingColorSpace: NSNull()]).render(
            output, toBitmap: &pixel, rowBytes: 4,
            bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
            format: .RGBA8, colorSpace: nil
        )
        let average = NSColor(red: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255,
                              blue: CGFloat(pixel[2]) / 255, alpha: 1)
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        average.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        return Color(hue: hue, saturation: min(0.4, saturation), brightness: min(0.85, max(0.62, brightness * 1.1)))
    }
}
