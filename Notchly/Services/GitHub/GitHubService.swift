import Foundation
import Observation
import os

/// Lo que muestra el área de GitHub: el cuadro de contribuciones y tus repos. Solo consulta cuando la abres,
/// como mucho cada 15 minutos, y guarda lo último en disco para que aparezca al instante.
@MainActor
@Observable
final class GitHubService {
    static let shared = GitHubService()

    private(set) var contributions: GitHubContributions?
    private(set) var repositories: [GitHubRepository]?
    /// Por qué falló la última consulta del cuadro (`nil` si salió bien).
    private(set) var problem: GitHubCLI.Failure?
    /// La última consulta de los repos falló.
    private(set) var repositoriesFailed = false
    private(set) var isLoading = false

    @ObservationIgnored private var lastAttempt: Date?
    @ObservationIgnored private let log = Logger(subsystem: "com.notchly.Notchly", category: "GitHub")

    private static let interval: TimeInterval = 15 * 60
    /// Después de un fallo se puede volver a probar antes, pero no en cada apertura del notch.
    private static let retryInterval: TimeInterval = 20

    private init() {
        contributions = Self.read(GitHubContributions.self, from: Self.contributionsFile)
        repositories = Self.read([GitHubRepository].self, from: Self.repositoriesFile)
    }

    func refreshIfNeeded(now: Date = .now) {
        if problem == nil, !repositoriesFailed, repositories != nil, let contributions,
           now.timeIntervalSince(contributions.fetchedAt) < Self.interval { return }
        if let lastAttempt, now.timeIntervalSince(lastAttempt) < Self.retryInterval { return }
        refresh()
    }

    func refresh() {
        guard !isLoading else { return }
        isLoading = true
        lastAttempt = .now
        Task {
            // Van por separado y a la vez: si una falla, la otra igual se ve.
            async let year: Void = loadContributions()
            async let list: Void = loadRepositories()
            _ = await (year, list)
            // Sin sesión no se sabe de quién es lo guardado.
            if problem == .notSignedIn { forget() }
            isLoading = false
        }
    }

    private func loadContributions() async {
        do {
            let data = try await GitHubCLI.graphQL(GitHubContributions.query)
            let fresh = try GitHubContributions(response: data, fetchedAt: .now)
            contributions = fresh
            problem = nil
            Self.write(fresh, to: Self.contributionsFile)
        } catch {
            problem = error as? GitHubCLI.Failure ?? .failed(error.localizedDescription)
            log.error("contribuciones: \(String(describing: error), privacy: .private)")
        }
    }

    private func loadRepositories() async {
        do {
            let fresh = try GitHubRepository.list(from: try await GitHubCLI.graphQL(GitHubRepository.query))
            repositories = fresh
            repositoriesFailed = false
            Self.write(fresh, to: Self.repositoriesFile)
        } catch {
            repositoriesFailed = true
            log.error("repos: \(String(describing: error), privacy: .private)")
        }
    }

    private func forget() {
        contributions = nil
        repositories = nil
        for file in [Self.contributionsFile, Self.repositoriesFile] { try? FileManager.default.removeItem(at: file) }
    }

    // MARK: - Lo último que se vio

    private static let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("com.notchly.Notchly", isDirectory: true)
    private static let contributionsFile = cache.appendingPathComponent("github-contributions.json")
    private static let repositoriesFile = cache.appendingPathComponent("github-repositories.json")

    private static func read<Value: Decodable>(_ type: Value.Type, from file: URL) -> Value? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    /// Solo lo puede leer tu usuario: los nombres y commits de los repos privados también van aquí.
    private static func write(_ value: some Encodable, to file: URL) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
}
