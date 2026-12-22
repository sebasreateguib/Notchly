import AppKit
import AVFoundation
import Observation
import SpeechModel

/// En qué va un dictado, para el notch.
enum DictationPhase: Equatable {
    case listening
    /// Solo se ve si tarda.
    case transcribing
    /// El micrófono no arrancó o el modelo falló.
    case failed
    /// Falta el permiso del micrófono: intentar de nuevo no sirve.
    case noMicrophone
    /// Se oyó tu voz, pero no salió ningún texto.
    case notUnderstood

    var isFailure: Bool { self == .failed || self == .noMicrophone || self == .notUnderstood }
}

/// Qué tan fuerte suena tu voz, de 0 a 1, para la llama y la luz del notch. Las medidas llegan unas 15 veces
/// por segundo; entre una y otra se pasa suave, para que en cada cuadro haya un valor.
@MainActor
final class DictationMeter {
    static let shared = DictationMeter()
    private var from = 0.0
    private var target = 0.0
    private var changed = Date.distantPast

    func add(_ level: Float) {
        let now = Date()
        from = self.level(at: now)
        target = Double(level)
        changed = now
    }

    func reset() {
        from = 0
        target = 0
    }

    /// Sube rápido y baja más despacio.
    func level(at date: Date) -> Double {
        let time = max(0, date.timeIntervalSince(changed))
        return target + (from - target) * exp(-time / (target > from ? 0.05 : 0.14))
    }
}

/// Dictado: mantienes una tecla, hablas y, al soltarla, el texto se escribe donde está el cursor. Todo
/// pasa en esta Mac, con Parakeet Ultra; el audio vive en memoria y se descarta al terminar.
@MainActor @Observable
final class DictationService {
    enum ModelState: Equatable {
        case missing
        /// De 0 a 1.
        case downloading(Double)
        case ready
        case failed(String)
    }

    static let shared = DictationService()
    /// Cuenta los dictados, para turnar los textos del notch.
    private(set) static var turn = 0

    private(set) var modelState: ModelState = SpeechModel.isDownloaded ? .ready : .missing
    /// `nil`: no hay dictado, el notch vuelve a lo suyo.
    @ObservationIgnored var onChange: ((DictationPhase?) -> Void)?

    @ObservationIgnored private let model = SpeechModel()
    @ObservationIgnored private let hotKey = DictationHotKey()
    @ObservationIgnored private let recorder = MicrophoneRecorder { level in
        Task { @MainActor in DictationMeter.shared.add(level) }
    }
    @ObservationIgnored private var phase: DictationPhase? {
        didSet { if phase != oldValue { onChange?(phase) } }
    }
    /// Cambia con cada dictado (y al cancelarlo): lo que quede pendiente de uno viejo se descarta.
    @ObservationIgnored private var session = 0
    /// Desde que empieza a escuchar hasta que el texto está escrito: no se puede empezar otro.
    @ObservationIgnored private var isBusy = false
    /// El micrófono está prendido: hasta que sueltas la tecla.
    @ObservationIgnored private var isRecording = false
    @ObservationIgnored private var holdTask: Task<Void, Never>?
    @ObservationIgnored private var limitTask: Task<Void, Never>?
    @ObservationIgnored private var unloadTask: Task<Void, Never>?

    /// Un toque más corto es un atajo o un descuido.
    private static let holdDelay: Duration = .milliseconds(150)
    /// Si la tecla se queda trabada, el micrófono no se queda prendido.
    private static let limit: Duration = .seconds(300)
    /// Sin dictar este rato, el modelo sale de la memoria. Volver a cargarlo es un instante.
    private static let keepLoaded: Duration = .seconds(120)
    private static let writingDelay: Duration = .milliseconds(500)
    /// Menos que esto no alcanza ni para una palabra (0.3 s).
    private static let minimumSamples = Int(SpeechModel.sampleRate * 0.3)

    private init() {
        hotKey.onPress = { [weak self] in self?.pressed() }
        hotKey.onRelease = { [weak self] in self?.released() }
        hotKey.onInterrupt = { [weak self] in self?.cancel() }
    }

    static var hasMicrophone: Bool { AVCaptureDevice.authorizationStatus(for: .audio) == .authorized }

    /// Sigue los Ajustes y los permisos; NotchWindowController lo llama cada segundo.
    func update() {
        if NotchSettings.dictation, modelState == .ready { hotKey.start() } else { hotKey.stop() }
    }

    func stop() {
        hotKey.stop()
        cancel()
    }

    // MARK: - El modelo

    func download() {
        if case .downloading = modelState { return }
        modelState = .downloading(0)
        Task {
            do {
                try await SpeechModel.download { fraction in
                    Task { @MainActor in
                        // Los avisos pueden llegar desordenados, o después de terminar.
                        if case .downloading(let current) = self.modelState, fraction > current {
                            self.modelState = .downloading(fraction)
                        }
                    }
                }
                modelState = .ready
                // La primera carga tarda: que no sea en el primer dictado.
                try? await model.load()
                scheduleUnload()
            } catch {
                modelState = .failed(error.localizedDescription)
            }
        }
    }

    private func scheduleUnload() {
        unloadTask?.cancel()
        unloadTask = Task { [model] in
            try? await Task.sleep(for: Self.keepLoaded)
            guard !Task.isCancelled else { return }
            await model.unload()
        }
    }

    // MARK: - Dictar

    private func pressed() {
        // Con la Mac bloqueada no: ahí solo se escribe la contraseña.
        guard !isBusy, !SoundSilence.isSilenced else { return }
        holdTask?.cancel()
        holdTask = Task { [weak self] in
            try? await Task.sleep(for: Self.holdDelay)
            guard !Task.isCancelled else { return }
            self?.begin()
        }
    }

    private func begin() {
        holdTask = nil
        guard Self.hasMicrophone else {
            // La primera vez macOS pregunta; si ya dijiste que no, el notch avisa y se arregla en Ajustes.
            if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
                AVCaptureDevice.requestAccess(for: .audio) { _ in }
            } else {
                session += 1
                fail(.noMicrophone)
            }
            return
        }
        session += 1
        Self.turn += 1
        isBusy = true
        isRecording = true
        let session = session
        DictationMeter.shared.reset()
        phase = .listening
        DictationSound.playStart()
        unloadTask?.cancel()
        // Se carga mientras hablas; si falla, se sabrá al transcribir.
        Task { try? await model.load() }
        Task {
            do {
                try await recorder.start()
            } catch {
                guard session == self.session else { return }
                fail()
            }
        }
        limitTask?.cancel()
        limitTask = Task { [weak self] in
            try? await Task.sleep(for: Self.limit)
            guard !Task.isCancelled else { return }
            self?.released()
        }
    }

    private func released() {
        holdTask?.cancel()
        holdTask = nil
        guard isRecording else { return }
        isRecording = false
        limitTask?.cancel()
        let session = session
        let writing = showWritingIfSlow(session: session)
        Task {
            defer { writing.cancel() }
            let samples = await recorder.stop()
            // La llama baja: ya no te escucha.
            DictationMeter.shared.add(0)
            guard session == self.session else { return }
            await finish(samples, session: session)
        }
    }

    private func finish(_ samples: [Float], session: Int) async {
        defer { scheduleUnload() }
        guard samples.count >= Self.minimumSamples else {
            isBusy = false
            phase = nil
            return
        }
        do {
            let text = try await model.transcribe(samples, words: NotchSettings.dictationWords,
                                                  language: Locale.current.language.languageCode?.identifier)
            guard session == self.session else { return }
            guard !text.isEmpty else { return finishEmpty(samples) }
            phase = nil
            // El espacio final separa este dictado del siguiente.
            await TextTyper.type(text + " ")
            isBusy = false
        } catch {
            guard session == self.session else { return }
            NSLog("Notchly dictado: %@", String(describing: error))
            fail()
        }
    }

    /// No salió texto: si hablaste, el notch lo dice; si te quedaste callado, se recoge y ya.
    private func finishEmpty(_ samples: [Float]) {
        guard !Self.hasVoice(samples) else { return fail(.notUnderstood) }
        isBusy = false
        phase = nil
    }

    /// Al menos 0.3 s por encima de −40 dB: más que el ruido de un cuarto, el doble tic o una tecla.
    private static func hasVoice(_ samples: [Float]) -> Bool {
        let window = Int(SpeechModel.sampleRate * 0.05)
        let loud = stride(from: 0, to: samples.count - window, by: window).count { start in
            samples[start..<start + window].reduce(0) { $0 + $1 * $1 } / Float(window) > 1e-4
        }
        return loud >= 6
    }

    /// Transcribir toma una décima: el notch sigue como estaba y se recoge con el texto. Solo si tarda más
    /// que `writingDelay` (un dictado muy largo) dice que está escribiendo, para que no parezca trabado.
    private func showWritingIfSlow(session: Int) -> Task<Void, Never> {
        Task { [weak self] in
            try? await Task.sleep(for: Self.writingDelay)
            guard !Task.isCancelled, let self, session == self.session, self.phase == .listening else { return }
            self.phase = .transcribing
        }
    }

    private func cancel() {
        holdTask?.cancel()
        holdTask = nil
        guard isRecording else { return }
        session += 1
        isRecording = false
        isBusy = false
        limitTask?.cancel()
        phase = nil
        Task { await recorder.stop() }
        scheduleUnload()
    }

    private func fail(_ failure: DictationPhase = .failed) {
        limitTask?.cancel()
        isRecording = false
        isBusy = false
        phase = failure
        let session = session
        Task {
            await recorder.stop()
            try? await Task.sleep(for: .seconds(1.6))
            if session == self.session, phase == failure { phase = nil }
        }
    }

    #if DEBUG
    /// Como si algo fallara al segundo de empezar; sin permiso del micrófono, ni empieza.
    func simulateFailure(_ failure: DictationPhase) async {
        session += 1
        guard failure != .noMicrophone else { return fail(failure) }
        Self.turn += 1
        DictationMeter.shared.reset()
        phase = .listening
        DictationSound.playStart()
        try? await Task.sleep(for: .seconds(1))
        fail(failure)
    }

    /// Transcribe un archivo como si lo hubieras dictado y devuelve el texto, sin escribirlo. `isSlow`: como un
    /// dictado muy largo, que tarda en transcribirse.
    func simulate(file: URL, isSlow: Bool) async -> String {
        guard let audio = try? AVAudioFile(forReading: file, commonFormat: .pcmFormatFloat32, interleaved: false),
              let buffer = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: AVAudioFrameCount(audio.length)),
              (try? audio.read(into: buffer)) != nil, let data = buffer.floatChannelData?[0] else { return "sin audio" }
        let samples = Array(UnsafeBufferPointer(start: data, count: Int(buffer.frameLength)))
        Self.turn += 1
        phase = .listening
        DictationSound.playStart()
        for step in 0..<45 {
            let start = min(samples.count, step * 1_067), end = min(samples.count, start + 1_067)
            let power = samples[start..<end].reduce(0) { $0 + $1 * $1 } / Float(max(1, end - start))
            DictationMeter.shared.add(MicrophoneRecorder.level(power: power))
            try? await Task.sleep(for: .milliseconds(67))
        }
        DictationMeter.shared.add(0)
        let writing = showWritingIfSlow(session: session)
        if isSlow { try? await Task.sleep(for: .seconds(1.6)) }
        let text = (try? await model.transcribe(samples, words: NotchSettings.dictationWords, language: "es")) ?? "falló"
        writing.cancel()
        if text.isEmpty { finishEmpty(samples) } else { phase = nil }
        scheduleUnload()
        return text
    }
    #endif
}
