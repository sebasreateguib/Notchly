import Foundation

/// Fuente de "qué está sonando". La UI solo habla con esto, así se puede cambiar de fuente
/// (adaptador de MediaRemote, AppleScript…) sin tocarla.
@MainActor
protocol NowPlayingProvider: AnyObject {
    /// Se llama con cada cambio. `nil` = no hay nada sonando.
    var onUpdate: ((NowPlaying?) -> Void)? { get set }

    func start()
    func stop()
    func send(_ command: MediaCommand)
    func seek(to position: TimeInterval)
    func setShuffle(_ mode: ShuffleMode)
    func setRepeat(_ mode: RepeatMode)
}
