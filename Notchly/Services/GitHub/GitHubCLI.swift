import Foundation

/// Consultas a GitHub con `gh`, la herramienta oficial de GitHub para la terminal. Usa la sesión que ya
/// iniciaste ahí: Notchly nunca ve ni guarda el token.
enum GitHubCLI {
    enum Failure: Error, Equatable {
        case notInstalled
        case notSignedIn
        case failed(String)
    }

    /// Dónde está `gh`. Una app abierta desde el Finder no tiene el `PATH` de la terminal, así que se busca en
    /// las carpetas donde lo dejan Homebrew, MacPorts, Nix y los instaladores.
    static var executable: URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return ["/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin", "\(home)/.local/bin",
                "\(home)/.nix-profile/bin", "/run/current-system/sw/bin"]
            .map { URL(fileURLWithPath: $0).appendingPathComponent("gh") }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    /// Lo que respondió una consulta GraphQL.
    static func graphQL(_ query: String) async throws -> Data {
        guard let executable else { throw Failure.notInstalled }
        return try await Task.detached(priority: .utility) {
            try run(executable, ["api", "graphql", "-f", "query=\(query)"])
        }.value
    }

    private static let timeout: TimeInterval = 20

    private static func run(_ executable: URL, _ arguments: [String]) throws -> Data {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        // Sin preguntas ni avisos: nadie los vería.
        process.environment = ProcessInfo.processInfo.environment.merging([
            "GH_PROMPT_DISABLED": "1", "GH_NO_UPDATE_NOTIFIER": "1", "NO_COLOR": "1",
        ]) { $1 }
        let output = Pipe(), errors = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = errors
        do { try process.run() } catch { throw Failure.failed(error.localizedDescription) }

        let watchdog = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: watchdog)
        let data = output.fileHandleForReading.readDataToEndOfFile()
        let message = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        watchdog.cancel()

        // `gh` sale con 4 cuando falta iniciar sesión; con un token vencido, GitHub responde 401.
        if process.terminationStatus == 4 || message.contains("HTTP 401") { throw Failure.notSignedIn }
        guard process.terminationStatus == 0 || hasAnswer(data) else { throw Failure.failed(message) }
        return data
    }

    /// GitHub puede responder casi todo y avisar de un error en una parte (un repo que no puedes leer): `gh`
    /// sale con error, pero lo demás sirve.
    private static func hasAnswer(_ data: Data) -> Bool {
        let answer = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        return answer?["data"] is [String: Any]
    }
}
