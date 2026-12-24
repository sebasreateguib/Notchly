@preconcurrency import AVFoundation
import SpeechModel

/// Graba el micrófono en memoria, ya en el formato del modelo (mono, 16 kHz). Nada se escribe al disco.
/// Prender el micrófono tarda un poco, así que todo pasa en su propia cola y no en el hilo principal.
final class MicrophoneRecorder: @unchecked Sendable {
    enum Failure: Error { case noMicrophone }

    /// Qué tan fuerte suena, de 0 a 1. Llega unas 15 veces por segundo, en el hilo del audio.
    private let onLevel: @Sendable (Float) -> Void
    private let queue = DispatchQueue(label: "com.notchly.dictation", qos: .userInteractive)
    private let lock = NSLock()
    private var samples: [Float] = []
    /// Solo se toca en `queue`. Uno nuevo por dictado: así usa el micrófono elegido en ese momento.
    private var engine: AVAudioEngine?

    init(onLevel: @escaping @Sendable (Float) -> Void) {
        self.onLevel = onLevel
    }

    func start() async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            queue.async { done.resume(with: Result { try self.startNow() }) }
        }
    }

    /// Apaga el micrófono y devuelve lo grabado.
    @discardableResult
    func stop() async -> [Float] {
        await withCheckedContinuation { done in
            queue.async {
                if let engine = self.engine {
                    engine.inputNode.removeTap(onBus: 0)
                    engine.stop()
                }
                self.engine = nil
                self.lock.lock()
                let recorded = self.samples
                self.samples = []
                self.lock.unlock()
                done.resume(returning: recorded)
            }
        }
    }

    private func startNow() throws {
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0,
              let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: SpeechModel.sampleRate,
                                         channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: format, to: target) else { throw Failure.noMicrophone }
        lock.lock()
        samples = []
        lock.unlock()
        input.installTap(onBus: 0, bufferSize: AVAudioFrameCount(format.sampleRate / 15), format: format) { [weak self] buffer, _ in
            self?.receive(buffer, converter: converter, target: target)
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            throw error
        }
        self.engine = engine
    }

    private func receive(_ buffer: AVAudioPCMBuffer, converter: AVAudioConverter, target: AVAudioFormat) {
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * target.sampleRate / buffer.format.sampleRate) + 32
        guard let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return }
        // El conversor pide audio hasta que se le dice que no hay más por ahora.
        nonisolated(unsafe) var isGiven = false
        converter.convert(to: output, error: nil) { _, status in
            if isGiven {
                status.pointee = .noDataNow
                return nil
            }
            isGiven = true
            status.pointee = .haveData
            return buffer
        }
        guard let data = output.floatChannelData?[0], output.frameLength > 0 else { return }
        let chunk = Array(UnsafeBufferPointer(start: data, count: Int(output.frameLength)))
        lock.lock()
        samples += chunk
        lock.unlock()
        let power = chunk.reduce(0) { $0 + $1 * $1 } / Float(chunk.count)
        onLevel(Self.level(power: power))
    }

    /// De −50 dB (silencio de un cuarto) a −8 dB (voz muy fuerte y cerca).
    static func level(power: Float) -> Float {
        min(1, max(0, (10 * log10(max(power, 1e-9)) + 50) / 42))
    }
}
