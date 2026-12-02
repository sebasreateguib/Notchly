import Foundation

/// Vigila el límite de la sesión (la ventana de 5 horas) de Claude Code y Codex aunque el notch esté
/// cerrado, y avisa una sola vez por ventana al pasar el 80 %, el 90 % y al acabarse. Si se acabó, avisa
/// también cuando se reinicia («Claude is back»), a la hora justa del reinicio.
///
/// Es liviano: no lee las transcripciones (eso lo hace `ProviderUsageService` solo con el panel
/// abierto). De Claude lee el archivo que deja la statusline; de Codex, la última sesión con límites.
/// Si están activados los límites desde la cuenta, también los usa (con su caché de 5 minutos).
@MainActor
final class UsageLimitMonitor {
    /// Se cruzó un umbral (el aviso con lo usado de verdad y cuándo se reinicia) o un límite agotado se
    /// reinició (`UsageLimitNotice.isBack`). Devuelve si se pudo mostrar: si no (el notch estaba abierto,
    /// por ejemplo), se vuelve a intentar en la próxima lectura.
    var onThreshold: ((UsageLimitNotice) -> Bool)?

    static let thresholds = [80, 90, 100]
    private static let interval: Duration = .seconds(60)
    /// Dos lecturas son de la misma ventana si su reinicio cae a menos de esto (Codex lo calcula a partir
    /// de la hora del evento y puede moverse unos segundos).
    private static let sameWindowTolerance: TimeInterval = 30 * 60
    private static let defaultsKey = "usageLimitNotified"
    /// Pasado esto desde el reinicio, ya no se avisa la vuelta (por ejemplo, si la Mac estuvo apagada):
    /// sería una noticia vieja.
    private static let backFreshness: TimeInterval = 30 * 60

    private var task: Task<Void, Never>?

    func start() {
        guard task == nil else { return }
        task = Task { [weak self] in
            // Un momento después de abrir la app, para no tapar la bienvenida.
            try? await Task.sleep(for: .seconds(8))
            while !Task.isCancelled {
                await self?.check()
                // Cada minuto o, si antes se reinicia un límite agotado, justo en ese momento.
                try? await Task.sleep(for: self?.nextWait() ?? Self.interval)
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
    }

    private func check() async {
        guard NotchSettings.usageLimitAlertsEnabled else { return }
        checkBack(now: .now)
        let fromAccount = (claude: NotchSettings.claudeAccountLimits, codex: NotchSettings.codexAccountLimits)
        let sessions = await Task.detached(priority: .utility) {
            await Self.sessionWindows(fromAccount: fromAccount)
        }.value
        for (agent, window) in sessions { evaluate(agent, window) }
    }

    /// Lo único que importa aquí: la ventana de la sesión de cada proveedor, si se sabe.
    nonisolated private static func sessionWindows(fromAccount: (claude: Bool, codex: Bool)) async
        -> [(AgentKind, UsageWindow)]
    {
        let now = Date()
        var result: [(AgentKind, UsageWindow)] = []
        if UsageProviders.isInstalled(.claude) {
            var windows = UsageReaders.claudeLimits(now: now).windows
            if fromAccount.claude, case .limits(let account, _) = await ClaudeAccountLimits.shared.fetch() {
                windows = account
            }
            if let session = sessionWindow(in: windows, now: now) { result.append((.claude, session)) }
        }
        if UsageProviders.isInstalled(.codex) {
            var windows = UsageReaders.codexLatestLimits(now: now)
            if fromAccount.codex, case .limits(let account, _) = await CodexAccountLimits.shared.fetch() {
                windows = account
            }
            if let session = sessionWindow(in: windows, now: now) { result.append((.codex, session)) }
        }
        return result
    }

    /// La ventana de 5 horas (o, si no se llama así, la más corta), si no se reinició ya.
    nonisolated private static func sessionWindow(in windows: [UsageWindow], now: Date) -> UsageWindow? {
        let session = windows.first { $0.label == "5h" } ?? windows.first
        guard let session, !session.hasReset(at: now) else { return nil }
        return session
    }

    // MARK: - Umbrales

    /// Lo último avisado de cada proveedor: en qué ventana (su reinicio) y hasta qué umbral. Se guarda
    /// para que, al volver a abrir la app, no se repita un aviso ya visto.
    private struct Notified: Codable {
        var resetsAt: Double?
        var threshold: Int
        /// Cuánto dura la ventana ("5h"), para el aviso de vuelta. Opcional: los registros guardados antes
        /// no lo traen.
        var windowLabel: String?
    }

    private func evaluate(_ agent: AgentKind, _ window: UsageWindow) {
        let percent = Int(window.usedPercent.rounded(.down))
        // Solo el umbral más alto que se cruzó: de 70 % a 95 % se avisa el 90 %, no los dos.
        guard let reached = Self.thresholds.last(where: { percent >= $0 }) else { return }

        var notified = load()
        let previous = notified[agent.rawValue]
        let reset = window.resetsAt?.timeIntervalSince1970
        let sameWindow: Bool = {
            guard let previous else { return false }
            switch (previous.resetsAt, reset) {
            case (let old?, let new?): return abs(old - new) < Self.sameWindowTolerance
            case (nil, nil): return true
            default: return false
            }
        }()
        if sameWindow, let previous, previous.threshold >= reached { return }

        let notice = UsageLimitNotice(agent: agent, usedPercent: window.usedPercent, resetsAt: window.resetsAt,
                                      windowLabel: window.label)
        guard onThreshold?(notice) == true else { return }
        notified[agent.rawValue] = Notified(resetsAt: reset, threshold: reached, windowLabel: window.label)
        save(notified)
    }

    // MARK: - De vuelta

    /// Los límites agotados cuyo reinicio ya llegó: se avisa la vuelta una vez y se olvidan (la ventana
    /// nueva empieza de cero). Si el reinicio fue hace mucho, se olvidan sin avisar.
    private func checkBack(now: Date) {
        var notified = load()
        var changed = false
        var shown = false
        for (key, record) in notified {
            guard record.threshold >= 100, let reset = record.resetsAt else { continue }
            let since = now.timeIntervalSince1970 - reset
            guard since >= 0 else { continue }
            if since <= Self.backFreshness, let agent = AgentKind(rawValue: key) {
                // Una tarjeta por lectura: si Claude y Codex vuelven a la vez, la segunda no tapa a la
                // primera, sale en la lectura siguiente. Con el notch abierto tampoco se puede mostrar.
                guard !shown, onThreshold?(.back(agent, windowLabel: record.windowLabel ?? "5h")) == true else {
                    continue
                }
                shown = true
            }
            notified[key] = nil
            changed = true
        }
        if changed { save(notified) }
    }

    /// Cuánto esperar hasta la próxima lectura: un minuto, o menos si antes se reinicia un límite agotado.
    private func nextWait(now: Date = .now) -> Duration {
        let pending = load().values.compactMap { $0.threshold >= 100 ? $0.resetsAt : nil }
            .map { $0 - now.timeIntervalSince1970 }
            .filter { $0 > 0 }
        guard let soonest = pending.min(), soonest < 60 else { return Self.interval }
        // Un segundo después del reinicio, para no llegar antes de tiempo.
        return .seconds(soonest + 1)
    }

    private func load() -> [String: Notified] {
        guard let data = UserDefaults.standard.data(forKey: Self.defaultsKey),
              let decoded = try? JSONDecoder().decode([String: Notified].self, from: data) else { return [:] }
        return decoded
    }

    private func save(_ notified: [String: Notified]) {
        if let data = try? JSONEncoder().encode(notified) {
            UserDefaults.standard.set(data, forKey: Self.defaultsKey)
        }
    }
}
