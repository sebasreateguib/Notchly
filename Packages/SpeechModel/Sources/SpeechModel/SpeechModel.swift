import FluidAudio
import Foundation

/// Parakeet Ultra: pasa voz a texto en esta Mac, en 25 idiomas europeos. Se descarga una vez (unos
/// 630 MB) y desde ahí no necesita internet.
public actor SpeechModel {
    private static let version = AsrModelVersion.ultra
    /// Lo que espera el modelo: mono, a 16 kHz.
    public static let sampleRate = 16_000.0
    /// El modelo no acepta audios muy cortos: se completan con silencio.
    private static let minimumSamples = 20_000

    private var loading: Task<AsrManager, Error>?

    public init() {}

    /// La carpeta es la de FluidAudio: si otra app ya bajó este modelo ahí, no se baja de nuevo.
    public static var isDownloaded: Bool {
        AsrModels.modelsExist(at: AsrModels.defaultCacheDirectory(for: version), version: version)
    }

    /// `progress` va de 0 a 1 y llega en cualquier hilo.
    public static func download(progress: @escaping @Sendable (Double) -> Void) async throws {
        _ = try await AsrModels.download(version: version) { progress($0.fractionCompleted) }
    }

    /// Lo deja listo en memoria. La primera vez después de bajarlo tarda (macOS lo prepara para el chip);
    /// las demás, un instante.
    public func load() async throws {
        _ = try await manager()
    }

    public func unload() {
        loading = nil
    }

    /// `words`: palabras que conviene reconocer bien (nombres, términos de programación). `language`: el
    /// código del idioma (`es`); solo evita que salgan letras de otro alfabeto, no obliga a ese idioma.
    public func transcribe(_ samples: [Float], words: [String], language: String?) async throws -> String {
        let manager = try await manager()
        await manager.setCustomVocabulary(words.map { CustomVocabularyTerm(text: $0) })
        var padded = samples
        if padded.count < Self.minimumSamples {
            padded += [Float](repeating: 0, count: Self.minimumSamples - padded.count)
        }
        var state = try TdtDecoderState()
        let result = try await manager.transcribe(padded, decoderState: &state,
                                                  language: language.flatMap(Language.init(rawValue:)))
        return result.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func manager() async throws -> AsrManager {
        if let loading { return try await loading.value }
        let task = Task {
            let models = try await AsrModels.loadFromCache(version: Self.version)
            let manager = AsrManager(config: .default)
            try await manager.loadModels(models)
            return manager
        }
        loading = task
        do {
            return try await task.value
        } catch {
            loading = nil
            throw error
        }
    }
}
