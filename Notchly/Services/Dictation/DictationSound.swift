import AppKit

/// El doble tic de cuando el dictado empieza a escuchar (assets/sounds/dictado, de
/// `tools/generar-sonido-dictado.py`). Queda cargado: tiene que sonar apenas aprietas la tecla.
@MainActor
enum DictationSound {
    private static let start: NSSound? = {
        guard let url = Bundle.main.url(forResource: "start", withExtension: "wav", subdirectory: "assets/sounds/dictado")
        else { return nil }
        let sound = NSSound(contentsOf: url, byReference: false)
        sound?.volume = 0.5
        return sound
    }()

    static func playStart() {
        guard NotchSettings.dictationSound else { return }
        start?.stop()
        start?.play()
    }
}
