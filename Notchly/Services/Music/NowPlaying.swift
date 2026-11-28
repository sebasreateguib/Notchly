import Foundation

/// Lo que está sonando ahora, venga de donde venga (adaptador de MediaRemote, AppleScript…).
struct NowPlaying: Equatable, Sendable {
    var title: String
    var artist: String?
    var album: String?
    /// App que reproduce (com.apple.Music, com.spotify.client…).
    var bundleIdentifier: String
    var isPlaying: Bool
    var duration: TimeInterval?
    /// Posición en el momento `timestamp`.
    var elapsed: TimeInterval
    var timestamp: Date
    var playbackRate: Double
    var artworkData: Data?
    /// Comandos que la app acepta ahora mismo. `nil` si no se sabe.
    var enabledCommands: Set<MediaCommand>?
    /// `nil` si la app no lo informa.
    var shuffleMode: ShuffleMode?
    var repeatMode: RepeatMode?

    /// Posición estimada en `date`, sin tener que preguntarle a la app cada segundo.
    func elapsed(at date: Date) -> TimeInterval {
        var position = elapsed
        if isPlaying {
            position += date.timeIntervalSince(timestamp) * (playbackRate > 0 ? playbackRate : 1)
        }
        if let duration { position = min(position, duration) }
        return max(0, position)
    }

    /// Apps de música que se muestran en el notch. Lo demás (videos de YouTube en el navegador,
    /// podcasts, etc.) MediaRemote también lo informa, pero Notchly lo ignora.
    static let musicApps: Set<String> = ["com.apple.Music", "com.spotify.client"]

    var isFromMusicApp: Bool { Self.musicApps.contains(bundleIdentifier) }

    /// Identifica la canción, para saber cuándo cambió.
    var trackID: String { "\(bundleIdentifier)|\(title)|\(artist ?? "")|\(album ?? "")" }

    func supports(_ command: MediaCommand) -> Bool {
        enabledCommands?.contains(command) ?? true
    }
}

/// Comandos de MediaRemote. Los números son los IDs de MediaRemote.
enum MediaCommand: Int, Sendable {
    case play = 0
    case pause = 1
    case togglePlayPause = 2
    case stop = 3
    case nextTrack = 4
    case previousTrack = 5
    case setRepeatMode = 25
    case setShuffleMode = 26
}

/// Modos de aleatorio. Los números son los de MediaRemote.
enum ShuffleMode: Int, Sendable {
    case off = 1
    case albums = 2
    case tracks = 3

    var isOn: Bool { self != .off }
}

/// Modos de repetición. Los números son los de MediaRemote.
enum RepeatMode: Int, Sendable {
    case off = 1
    case track = 2  // la canción en loop
    case all = 3

    /// Mismo ciclo que Apple Music: apagado → repetir todo → repetir la canción → apagado.
    var next: RepeatMode {
        switch self {
        case .off: .all
        case .all: .track
        case .track: .off
        }
    }
}
