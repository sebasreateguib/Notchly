import AVFoundation

/// Reproduce los sonidos de las teclas. Un `AVAudioEngine` con varias «voces» (reproductores) que
/// se turnan: cada tecla usa la siguiente voz libre, así al teclear rápido los sonidos se
/// montan unos sobre otros en vez de cortarse (como las 32 voces de Mechvibes).
///
/// Todo pasa en una cola propia de alta prioridad. Quien captura las teclas solo llama a `key`,
/// que no espera: lo demás (buffers, voces) vive aquí.
final class KeySoundEngine: @unchecked Sendable {
    private static let voiceCount = 16

    private let queue = DispatchQueue(label: "com.notchly.keysounds", qos: .userInteractive)
    private let engine = AVAudioEngine()
    private var voices: [AVAudioPlayerNode] = []
    private var nextVoice = 0
    private var pack: KeySoundPack?
    /// Teclas que están abajo: ignora las repeticiones y los «soltar» sin su «presionar».
    private var pressed: Set<String> = []
    private var wantsRunning = false
    private var configObserver: NSObjectProtocol?

    // MARK: - Arrancar y parar

    /// Prende el audio con este pack. Con otro pack, cambia los sonidos sin cortar el motor.
    func start(pack: KeySoundPack, volume: Float) {
        queue.async { [self] in
            install(pack)
            engine.mainMixerNode.outputVolume = volume
            wantsRunning = true
            runEngine()
            if configObserver == nil {
                // Cambió la salida de audio (audífonos, otro dispositivo): el motor se detiene solo.
                configObserver = NotificationCenter.default.addObserver(
                    forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
                ) { [weak self] _ in
                    guard let self else { return }
                    self.queue.async { if self.wantsRunning { self.runEngine() } }
                }
            }
        }
    }

    func stop() {
        queue.async { [self] in
            wantsRunning = false
            pressed.removeAll()
            voices.forEach { $0.stop() }
            engine.stop()
            if let configObserver { NotificationCenter.default.removeObserver(configObserver) }
            configObserver = nil
        }
    }

    func setVolume(_ volume: Float) {
        queue.async { [self] in engine.mainMixerNode.outputVolume = volume }
    }

    // MARK: - Teclas

    /// Una tecla bajó o subió. `name` es el nombre del pack («KeyA»…).
    func key(_ name: String, down: Bool) {
        queue.async { [self] in
            guard wantsRunning, pack != nil else { return }
            if down {
                guard pressed.insert(name).inserted else { return }
            } else {
                guard pressed.remove(name) != nil else { return }
            }
            guard let buffer = pack?.buffer(for: name, down: down), !voices.isEmpty else { return }
            let voice = voices[nextVoice]
            nextVoice = (nextVoice + 1) % voices.count
            voice.scheduleBuffer(buffer, at: nil, options: .interrupts, completionHandler: nil)
            if !voice.isPlaying { voice.play() }
        }
    }

    // MARK: - Interno (siempre en `queue`)

    /// Arma las voces con el formato del pack. El mezclador convierte lo que haga falta a la salida.
    private func install(_ newPack: KeySoundPack) {
        voices.forEach { voice in
            voice.stop()
            engine.detach(voice)
        }
        voices = (0..<Self.voiceCount).map { _ in
            let voice = AVAudioPlayerNode()
            engine.attach(voice)
            engine.connect(voice, to: engine.mainMixerNode, format: newPack.format)
            return voice
        }
        nextVoice = 0
        pressed.removeAll()
        pack = newPack
    }

    private func runEngine() {
        if !engine.isRunning {
            engine.prepare()
            do { try engine.start() } catch { return }
        }
        // Tras detenerse, las voces hay que volver a ponerlas en marcha.
        voices.forEach { if !$0.isPlaying { $0.play() } }
    }
}
