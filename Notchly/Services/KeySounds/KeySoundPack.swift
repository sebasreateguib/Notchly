import AVFoundation

/// Un pack de sonidos de teclado en el formato de Mechvibes (config.json v2 «single»): una carpeta con
/// UN archivo de audio largo donde están todos los sonidos uno tras otro, y un `config.json` que
/// dice, por cada tecla, en qué milisegundos del audio empieza y termina su sonido:
///
///     "KeyA": { "timing": [[31542, 31627], [31627, 31712]] }
///
/// El primer par suena al presionar la tecla y el segundo al soltarla. Con un solo par, soltar no suena.
///
/// Al cargar, el audio se decodifica una vez y se recorta un buffer por cada sonido (con un fundido
/// de 2 ms al entrar y de 5 ms al salir, para que no haya chasquidos). Tocar una tecla es solo
/// mandar el buffer ya listo: no se recorta ni se reserva memoria en el momento.
final class KeySoundPack: @unchecked Sendable {
    struct Info: Identifiable, Hashable, Sendable {
        let id: String
        let name: String
        let directory: URL
    }

    private struct Sounds {
        var down: AVAudioPCMBuffer?
        var up: AVAudioPCMBuffer?
    }

    enum LoadError: Error {
        case missingConfig, missingAudio, unreadableAudio
    }

    let info: Info
    let format: AVAudioFormat
    private let sounds: [String: Sounds]

    private init(info: Info, format: AVAudioFormat, sounds: [String: Sounds]) {
        self.info = info
        self.format = format
        self.sounds = sounds
    }

    func buffer(for name: String, down: Bool) -> AVAudioPCMBuffer? {
        guard let entry = sounds[name] else { return nil }
        return down ? entry.down : entry.up
    }

    // MARK: - Packs disponibles

    /// Los packs que vienen dentro de la app (assets/keysounds/<id>/).
    static func available() -> [Info] {
        guard let root = Bundle.main.resourceURL?.appendingPathComponent("assets/keysounds"),
              let folders = try? FileManager.default.contentsOfDirectory(
                at: root, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
        else { return [] }
        return folders.compactMap { folder in
            guard let config = try? readConfig(in: folder) else { return nil }
            return Info(id: folder.lastPathComponent, name: config.name ?? folder.lastPathComponent,
                        directory: folder)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    // MARK: - Cargar

    private struct Config: Decodable {
        struct Definition: Decodable {
            let timing: [[Double]]?
            /// Un pack «multi» nombra el archivo de cada tecla. Sin esto, se usa el audio de todo el pack.
            let audioFile: String?
        }
        let name: String?
        let audioFile: String?
        let definitions: [String: Definition]?
    }

    private static func readConfig(in folder: URL) throws -> Config {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("config.json")) else {
            throw LoadError.missingConfig
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(Config.self, from: data)
    }

    /// Decodifica el audio y deja listo un buffer por sonido. Tarda unas décimas de segundo: no se
    /// llama desde el hilo principal.
    static func load(_ info: Info) throws -> KeySoundPack {
        let config = try readConfig(in: info.directory)
        var decoded: [String: AVAudioPCMBuffer] = [:]
        var format: AVAudioFormat?

        func audio(named name: String) throws -> AVAudioPCMBuffer {
            if let cached = decoded[name] { return cached }
            let url = info.directory.appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: url.path) else { throw LoadError.missingAudio }
            let file = try AVAudioFile(forReading: url)
            guard file.length > 0, file.length < Int64(AVAudioFrameCount.max),
                  let whole = AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                                frameCapacity: AVAudioFrameCount(file.length))
            else { throw LoadError.unreadableAudio }
            if let format,
               format.sampleRate != file.processingFormat.sampleRate
                || format.channelCount != file.processingFormat.channelCount {
                throw LoadError.unreadableAudio
            }
            try file.read(into: whole)
            format = file.processingFormat
            decoded[name] = whole
            return whole
        }

        var sounds: [String: Sounds] = [:]
        for (key, definition) in config.definitions ?? [:] {
            guard let timing = definition.timing, timing.allSatisfy({ $0.count == 2 }),
                  let name = definition.audioFile ?? config.audioFile,
                  let whole = try? audio(named: name)
            else { continue }
            func slice(_ index: Int) -> AVAudioPCMBuffer? {
                timing.indices.contains(index) ? cut(whole, from: timing[index][0], to: timing[index][1]) : nil
            }
            sounds[key] = Sounds(down: slice(0), up: slice(1))
        }
        guard let format, !sounds.isEmpty else { throw LoadError.missingAudio }
        return KeySoundPack(info: info, format: format, sounds: sounds)
    }

    private static let fadeIn = 0.002
    private static let fadeOut = 0.005

    /// El tramo entre `startMs` y `endMs`, con los fundidos de entrada y salida.
    private static func cut(_ source: AVAudioPCMBuffer, from startMs: Double, to endMs: Double) -> AVAudioPCMBuffer? {
        let rate = source.format.sampleRate
        let start = Int(startMs / 1000 * rate)
        let end = min(Int(endMs / 1000 * rate), Int(source.frameLength))
        guard start >= 0, end > start,
              let input = source.floatChannelData,
              let out = AVAudioPCMBuffer(pcmFormat: source.format, frameCapacity: AVAudioFrameCount(end - start)),
              let output = out.floatChannelData
        else { return nil }

        let count = end - start
        out.frameLength = AVAudioFrameCount(count)
        // Cada fundido ocupa como mucho la mitad del sonido, para que no se pisen.
        let fadeInFrames = min(Int(fadeIn * rate), count / 2)
        let fadeOutFrames = min(Int(fadeOut * rate), count / 2)
        for channel in 0..<Int(source.format.channelCount) {
            for frame in 0..<count {
                var sample = input[channel][start + frame]
                if frame < fadeInFrames { sample *= Float(frame) / Float(fadeInFrames) }
                let remaining = count - 1 - frame
                if remaining < fadeOutFrames { sample *= Float(remaining) / Float(fadeOutFrames) }
                output[channel][frame] = sample
            }
        }
        return out
    }
}
