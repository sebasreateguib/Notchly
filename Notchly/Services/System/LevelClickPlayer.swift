import AppKit

/// El clic de la línea de volumen y de brillo (assets/sounds/level-click.mp3).
/// Cada cambio usa un reproductor nuevo, así los pasos seguidos se oyen uno sobre otro
/// en vez de cortarse.
@MainActor
enum LevelClickPlayer {
    private static var playing: [NSSound] = []

    static func play() {
        guard let url = Bundle.main.url(forResource: "level-click", withExtension: "mp3",
                                         subdirectory: "assets/sounds"),
              let sound = NSSound(contentsOf: url, byReference: true)
        else { return }
        sound.volume = 0.55
        playing.removeAll { !$0.isPlaying }
        playing.append(sound)
        sound.play()
    }
}
