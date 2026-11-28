import Foundation
import os

/// Lee "qué está sonando" de cualquier app con mediaremote-adapter (github.com/ungive/mediaremote-adapter).
///
/// Desde macOS 15.4, MediaRemote solo responde a procesos con un entitlement especial.
/// `/usr/bin/perl` lo tiene, así que el adaptador corre dentro de perl y nos manda JSON por stdout.
/// Es lo mismo que usa boring.notch. Una actualización de macOS podría romperlo: por eso va detrás
/// de `NowPlayingProvider`.
@MainActor
final class MediaRemoteAdapterProvider: NowPlayingProvider {
    var onUpdate: ((NowPlaying?) -> Void)?

    private let paths: Paths
    private var process: Process?
    private var readTask: Task<Void, Never>?
    private var restartAttempts = 0
    private var isStopping = false
    private let log = Logger(subsystem: "com.notchly.Notchly", category: "MediaRemoteAdapter")

    struct Paths {
        let script: URL
        let framework: URL

        /// Las copias que mete en la app `tools/build-mediaremote-adapter.sh`.
        static func bundled() -> Paths? {
            guard
                let script = Bundle.main.url(forResource: "mediaremote-adapter", withExtension: "pl",
                                             subdirectory: "MediaRemoteAdapter"),
                let framework = Bundle.main.privateFrameworksURL?
                    .appendingPathComponent("MediaRemoteAdapter.framework"),
                FileManager.default.fileExists(atPath: framework.path)
            else { return nil }
            return Paths(script: script, framework: framework)
        }
    }

    init?(paths: Paths? = .bundled()) {
        guard let paths else { return nil }
        self.paths = paths
    }

    func start() {
        guard process == nil else { return }
        isStopping = false

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        // --no-diff: cada línea trae el estado completo (más simple que ir mezclando diffs).
        // Los cambios son pocos (canción, play/pausa, seek), así que repetir la carátula no pesa.
        process.arguments = [paths.script.path, paths.framework.path,
                             "stream", "--no-diff", "--micros", "--debounce=50"]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { [weak self] _ in
            Task { @MainActor in self?.processEnded() }
        }

        do {
            try process.run()
        } catch {
            log.error("No se pudo lanzar el adaptador: \(error.localizedDescription)")
            return
        }
        self.process = process

        // Lee y decodifica fuera del hilo principal; solo el resultado vuelve al MainActor.
        let handle = output.fileHandleForReading
        readTask = Task.detached { [weak self] in
            do {
                for try await line in handle.bytes.lines {
                    let nowPlaying = AdapterMessage.decode(line)
                    await self?.deliver(nowPlaying)
                }
            } catch {}
        }
    }

    func stop() {
        isStopping = true
        readTask?.cancel()
        readTask = nil
        process?.terminate()
        process = nil
    }

    func send(_ command: MediaCommand) {
        run(["send", String(command.rawValue)])
    }

    func seek(to position: TimeInterval) {
        run(["seek", String(Int(max(0, position) * 1_000_000))])
    }

    func setShuffle(_ mode: ShuffleMode) {
        run(["shuffle", String(mode.rawValue)])
    }

    func setRepeat(_ mode: RepeatMode) {
        run(["repeat", String(mode.rawValue)])
    }

    // MARK: - Privado

    private func deliver(_ nowPlaying: NowPlaying?) {
        restartAttempts = 0
        onUpdate?(nowPlaying)
    }

    /// Si perl se cae, lo relanza con espera creciente (1, 2, 4… hasta 30 s).
    private func processEnded() {
        process = nil
        guard !isStopping else { return }
        restartAttempts += 1
        let delay = min(30, pow(2, Double(restartAttempts - 1)))
        log.warning("El adaptador terminó; reintento en \(delay) s")
        Task {
            try? await Task.sleep(for: .seconds(delay))
            guard !self.isStopping else { return }
            self.start()
        }
    }

    /// Comandos sueltos (play, seek…): un perl corto que termina solo.
    private func run(_ arguments: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = [paths.script.path, paths.framework.path] + arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
    }
}

/// Una línea del `stream` del adaptador.
private struct AdapterMessage: Decodable {
    let type: String
    let payload: Payload

    struct Payload: Decodable {
        let title: String?
        let artist: String?
        let album: String?
        let bundleIdentifier: String?
        let playing: Bool?
        let durationMicros: Double?
        let elapsedTimeMicros: Double?
        let timestampEpochMicros: Double?
        let playbackRate: Double?
        let artworkData: String?
        let shuffleMode: Int?
        let repeatMode: Int?
        let supportedCommands: [Command]?

        struct Command: Decodable {
            let id: Int
            let enabled: Bool?
            let options: Options?
        }

        /// Las opciones de un comando son un diccionario libre; solo leemos estas dos claves.
        /// Apple Music no llena `shuffleMode`/`repeatMode`, pero sí informa el modo actual aquí.
        struct Options: Decodable {
            let shuffleMode: Int?
            let repeatMode: Int?

            private struct Key: CodingKey {
                var stringValue: String
                var intValue: Int? { nil }
                init(stringValue: String) { self.stringValue = stringValue }
                init?(intValue: Int) { nil }
            }

            init(from decoder: Decoder) throws {
                let container = try decoder.container(keyedBy: Key.self)
                shuffleMode = try? container.decode(Int.self, forKey: Key(stringValue: "kMRMediaRemoteCommandInfoShuffleMode"))
                repeatMode = try? container.decode(Int.self, forKey: Key(stringValue: "kMRMediaRemoteCommandInfoRepeatMode"))
            }
        }
    }

    /// `nil` si la línea no se entiende o si no hay nada sonando.
    static func decode(_ line: String) -> NowPlaying? {
        guard let data = line.data(using: .utf8),
              let message = try? JSONDecoder().decode(AdapterMessage.self, from: data),
              message.type == "data"
        else { return nil }

        let p = message.payload
        // Sin título, app o estado, el adaptador considera que no hay nada sonando.
        guard let title = p.title, let bundle = p.bundleIdentifier, let playing = p.playing else { return nil }

        let commands = p.supportedCommands.map { list in
            Set(list.filter { $0.enabled ?? true }.compactMap { MediaCommand(rawValue: $0.id) })
        }
        let options = p.supportedCommands?.compactMap(\.options) ?? []
        let shuffle = p.shuffleMode ?? options.lazy.compactMap(\.shuffleMode).first
        let repeating = p.repeatMode ?? options.lazy.compactMap(\.repeatMode).first
        return NowPlaying(
            title: title,
            artist: p.artist,
            album: p.album,
            bundleIdentifier: bundle,
            isPlaying: playing,
            duration: p.durationMicros.map { $0 / 1_000_000 },
            elapsed: (p.elapsedTimeMicros ?? 0) / 1_000_000,
            timestamp: p.timestampEpochMicros.map { Date(timeIntervalSince1970: $0 / 1_000_000) } ?? Date(),
            playbackRate: p.playbackRate ?? (playing ? 1 : 0),
            artworkData: p.artworkData.flatMap { Data(base64Encoded: $0) },
            enabledCommands: commands,
            shuffleMode: shuffle.flatMap(ShuffleMode.init(rawValue:)),
            repeatMode: repeating.flatMap(RepeatMode.init(rawValue:))
        )
    }
}
