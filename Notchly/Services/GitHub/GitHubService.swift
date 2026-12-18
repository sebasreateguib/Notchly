import Foundation
import Observation
import os

/// Lo que muestra el área de GitHub. Solo consulta cuando la abres, como mucho cada 15 minutos, y guarda lo
/// último en disco para que aparezca al instante.
@MainActor
@Observable
final class GitHubService {
    static let shared = GitHubService()

    private(set) var contributions: GitHubContributions?
    /// Por qué falló la última consulta (`nil` si salió bien).
    private(set) var problem: GitHubCLI.Failure?
    private(set) var isLoading = false

    @ObservationIgnored private var lastAttempt: Date?
    @ObservationIgnored private let log = Logger(subsystem: "com.notchly.Notchly", category: "GitHub")

    private static let interval: TimeInterval = 15 * 60
    /// Después de un fallo se puede volver a probar antes, pero no en cada apertura del notch.
    private static let retryInterval: TimeInterval = 20

    private init() {
        contributions = Self.readCache()
    }

    func refreshIfNeeded(now: Date = .now) {
        if problem == nil, let contributions, now.timeIntervalSince(contributions.fetchedAt) < Self.interval { return }
        if let lastAttempt, now.timeIntervalSince(lastAttempt) < Self.retryInterval { return }
        refresh()
    }

    func refresh() {
        guard !isLoading else { return }
        isLoading = true
        lastAttempt = .now
        Task {
            do {
                let data = try await GitHubCLI.graphQL(GitHubContributions.query)
                let fresh = try GitHubContributions(response: data, fetchedAt: .now)
                contributions = fresh
                problem = nil
                Self.writeCache(fresh)
            } catch let failure as GitHubCLI.Failure {
                problem = failure
                // Sin sesión no se sabe de quién es lo guardado.
                if failure == .notSignedIn { forget() }
                log.error("contribuciones: \(String(describing: failure), privacy: .private)")
            } catch {
                problem = .failed(error.localizedDescription)
                log.error("contribuciones: respuesta inesperada, \(error.localizedDescription, privacy: .private)")
            }
            isLoading = false
        }
    }

    private func forget() {
        contributions = nil
        try? FileManager.default.removeItem(at: Self.cacheFile)
    }

    // MARK: - Lo último que se vio

    private static let cacheFile = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("com.notchly.Notchly/github-contributions.json")

    private static func readCache() -> GitHubContributions? {
        guard let data = try? Data(contentsOf: cacheFile) else { return nil }
        return try? JSONDecoder().decode(GitHubContributions.self, from: data)
    }

    private static func writeCache(_ contributions: GitHubContributions) {
        guard let data = try? JSONEncoder().encode(contributions) else { return }
        try? FileManager.default.createDirectory(at: cacheFile.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        try? data.write(to: cacheFile, options: .atomic)
    }
}
