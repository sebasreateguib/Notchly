import Foundation
import Observation

/// El uso de cada proveedor de IA que la persona tiene en su Mac (ver `UsageReaders`). Solo se lee
/// mientras se está mirando (el panel de uso del notch abierto): cerrado, no hace nada.
@MainActor
@Observable
final class ProviderUsageService {
    /// Solo los proveedores que la persona tiene instalados.
    private(set) var providers: [ProviderUsage] = []
    /// Ya se leyó al menos una vez (antes, el panel muestra «Reading…»).
    private(set) var hasLoaded = false
    private(set) var isLoading = false
    private(set) var updatedAt: Date?

    @ObservationIgnored private let claudeIndex = ClaudeTranscriptIndex()
    @ObservationIgnored private let codexIndex = CodexSessionIndex()
    /// No se vuelve a leer antes de esto (abrir y cerrar el notch no relee cientos de MB).
    private static let minimumInterval: TimeInterval = 20

    /// Lee de nuevo si pasó un rato desde la última vez (o si `force`).
    func refresh(force: Bool = false) {
        guard !isLoading else { return }
        if !force, let updatedAt, Date().timeIntervalSince(updatedAt) < Self.minimumInterval { return }
        isLoading = true
        let index = claudeIndex
        let codexSessions = codexIndex
        let fromAccount = (claude: NotchSettings.claudeAccountLimits, codex: NotchSettings.codexAccountLimits)
        Task {
            let result = await Task.detached(priority: .utility) {
                await Self.load(claudeIndex: index, codexIndex: codexSessions, fromAccount: fromAccount)
            }.value
            providers = result
            hasLoaded = true
            isLoading = false
            updatedAt = Date()
        }
    }

    nonisolated private static func load(claudeIndex: ClaudeTranscriptIndex, codexIndex: CodexSessionIndex,
                                         fromAccount: (claude: Bool, codex: Bool)) async -> [ProviderUsage] {
        var result: [ProviderUsage] = []
        for agent in UsageProviders.supported where UsageProviders.isInstalled(agent) {
            switch agent {
            case .claude:
                let account = fromAccount.claude ? await ClaudeAccountLimits.shared.fetch() : nil
                result.append(await UsageReaders.claude(index: claudeIndex, account: account))
            case .codex:
                let account = fromAccount.codex ? await CodexAccountLimits.shared.fetch() : nil
                var codex = UsageReaders.codex(account: account)
                codex.insights = await codexIndex.insights()
                result.append(codex)
            case .cursor: result.append(UsageReaders.cursor())
            case .copilot, .omp, .opencode, .antigravity: break
            }
        }
        return result
    }
}
