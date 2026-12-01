import AVFoundation
import CoreAudio

/// Reproduce los sonidos de las teclas. Un `AVAudioEngine` con varias «voces» (reproductores) que
/// se turnan: cada tecla usa la siguiente voz libre, así al teclear rápido los sonidos se
/// montan unos sobre otros en vez de cortarse (como las 32 voces de Mechvibes).
///
/// Todo pasa en una cola propia de alta prioridad. Quien captura las teclas solo llama a `key`,
/// que no espera: lo demás (buffers, voces) vive aquí.
final class KeySoundEngine: @unchecked Sendable {
    private static let voiceCount = 16

    private let queue = DispatchQueue(label: "com.notchly.keysounds", qos: .userInteractive)
    private var engine = AVAudioEngine()
    private var volume: Float = 0.6
    private var voices: [AVAudioPlayerNode] = []
    private var nextVoice = 0
    private var pack: KeySoundPack?
    /// Teclas que están abajo: ignora las repeticiones y los «soltar» sin su «presionar».
    private var pressed: Set<String> = []
    private var wantsRunning = false
    private var configObserver: NSObjectProtocol?
    private var deviceListener: AudioObjectPropertyListenerBlock?
    private var retryCount = 0

    // MARK: - Arrancar y parar

    /// Prende el audio con este pack. Con otro pack, cambia los sonidos sin cortar el motor.
    func start(pack: KeySoundPack, volume: Float) {
        queue.async { [self] in
            self.volume = volume
            install(pack)
            wantsRunning = true
            runEngine()
            observeConfiguration()
            observeDefaultOutput()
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
            stopObservingDefaultOutput()
        }
    }

    func setVolume(_ volume: Float) {
        queue.async { [self] in
            self.volume = volume
            engine.mainMixerNode.outputVolume = volume
        }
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
            // Si la salida cambió y el motor no volvió a arrancar, se levanta aquí en vez de quedarse mudo.
            if !engine.isRunning { runEngine() }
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
            engine.mainMixerNode.outputVolume = volume
            engine.prepare()
            do { try engine.start() } catch {
                // Al cambiar de salida (AirPods…) el dispositivo tarda en estar listo: se reintenta.
                scheduleRetry()
                return
            }
        }
        retryCount = 0
        // Tras detenerse, las voces hay que volver a ponerlas en marcha.
        voices.forEach { if !$0.isPlaying { $0.play() } }
    }

    private func scheduleRetry() {
        guard wantsRunning, retryCount < 20 else { return }
        retryCount += 1
        queue.asyncAfter(deadline: .now() + 0.25) { [self] in
            if wantsRunning, !engine.isRunning { rebuildEngine() }
        }
    }

    /// Un motor nuevo, ligado a la salida que sea la predeterminada ahora. Las voces se vuelven a armar.
    private func rebuildEngine() {
        if let configObserver { NotificationCenter.default.removeObserver(configObserver) }
        configObserver = nil
        voices.forEach { $0.stop() }
        engine.stop()
        voices = []
        engine = AVAudioEngine()
        if let pack { install(pack) }
        runEngine()
        observeConfiguration()
    }

    /// La salida cambió: el motor se detiene solo.
    private func observeConfiguration() {
        guard configObserver == nil else { return }
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { [weak self] _ in
            guard let self else { return }
            self.queue.async { if self.wantsRunning { self.rebuildEngine() } }
        }
    }

    /// Cambió la salida predeterminada (audífonos que se conectan o se van): se rehace el motor.
    private func observeDefaultOutput() {
        guard deviceListener == nil else { return }
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            guard let self, self.wantsRunning else { return }
            self.retryCount = 0
            // Un respiro para que el dispositivo termine de negociar su formato.
            self.queue.asyncAfter(deadline: .now() + 0.3) { if self.wantsRunning { self.rebuildEngine() } }
        }
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, queue, listener)
        deviceListener = listener
    }

    private func stopObservingDefaultOutput() {
        guard let deviceListener else { return }
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, queue, deviceListener)
        self.deviceListener = nil
    }
}
