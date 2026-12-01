import AppKit

/// El clic de la línea de volumen y de brillo: «filamento», la muesca de un regulador de lámpara.
/// Hay un sonido por paso (assets/sounds/filamento, de `tools/generar-sonidos-nivel.py`): con más
/// nivel suena más claro. Cada cambio usa un reproductor nuevo, así los pasos seguidos se oyen uno
/// sobre otro en vez de cortarse.
@MainActor
enum LevelClickPlayer {
    private static let steps = 16
    private static var playing: [NSSound] = []

    /// `fraction`: el nivel al que llegó la barra, de 0 a 1.
    static func play(fraction: Double) {
        let step = Int((min(1, max(0, fraction)) * Double(steps)).rounded())
        guard let url = Bundle.main.url(forResource: String(format: "%02d", step), withExtension: "wav",
                                         subdirectory: "assets/sounds/filamento"),
              let sound = NSSound(contentsOf: url, byReference: true)
        else { return }
        sound.volume = 0.55
        playing.removeAll { !$0.isPlaying }
        playing.append(sound)
        sound.play()
    }
}
