import Foundation
import os

/// Los límites de Codex (lo que te queda de tu plan) leídos de tu cuenta de ChatGPT, para que se vean
/// aunque no hayas usado Codex hace tiempo (en el disco solo quedan los de la última sesión).
///
/// Es **opcional y empieza apagado** (Ajustes → Agents → Usage). Al activarlo:
/// 1. Lee el inicio de sesión que Codex ya guardó en `~/.codex/auth.json` (o en `$CODEX_HOME`).
/// 2. Pregunta a `chatgpt.com/backend-api/wham/usage` cuánto llevas usado. Es una petición de lectura:
///    no manda mensajes ni cambia nada de tu cuenta. Ese endpoint no está documentado y puede cambiar;
///    si falla, Notchly sigue con lo que haya en el disco.
///
/// El token solo se lee, **nunca se renueva** (Codex lo hace al usarse), y no se guarda en ningún
/// sitio. Como mucho, una consulta cada 5 minutos. Según tu plan hay una ventana de 5 horas y una
/// semanal, o una sola (por ejemplo, de 30 días en el plan gratis): se muestran las que haya.
actor CodexAccountLimits {
    static let shared = CodexAccountLimits()

    private let log = Logger(subsystem: "com.notchly.Notchly", category: "CodexAccountLimits")
    private var cached: AccountLimitsOutcome?
    private var lastAttempt: Date?

    private static let interval: TimeInterval = 5 * 60
    private static let endpoint = URL(string: "https://chatgpt.com/backend-api/wham/usage")!

    /// Los límites actuales: de la caché si hace poco que se consultó, si no de la cuenta.
    func fetch(now: Date = .now) async -> AccountLimitsOutcome {
        if let cached, let lastAttempt, now.timeIntervalSince(lastAttempt) < Self.interval { return cached }
        let outcome = await load(now: now)
        lastAttempt = now
        // Un fallo pasajero no borra los últimos límites buenos (se verán como «medido hace…»).
        if case .failed = outcome, case .limits? = cached { return cached ?? outcome }
        cached = outcome
        return outcome
    }

    /// Tras cambiar el interruptor: la próxima vez consulta sin esperar.
    func reset() {
        cached = nil
        lastAttempt = nil
    }

    // MARK: - Consulta

    static var authFile: URL {
        let base = ProcessInfo.processInfo.environment["CODEX_HOME"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")
        return base.appendingPathComponent("auth.json")
    }

    private func load(now: Date) async -> AccountLimitsOutcome {
        guard let data = try? Data(contentsOf: Self.authFile) else { return .noCredentials }
        switch Self.parseCredentials(data, now: now) {
        case .failure(let outcome): return outcome
        case .success(let credentials): return await Self.request(credentials, now: now, log: log)
        }
    }

    struct Credentials: Sendable, Equatable {
        let accessToken: String
        let accountID: String?
    }

    enum CredentialsResult: Equatable {
        case success(Credentials)
        case failure(AccountLimitsOutcome)
    }

    /// `{"auth_mode": "chatgpt", "tokens": {"access_token": "<JWT>", "account_id": "…", …}}`.
    /// Con una clave de API (sin tokens de ChatGPT) no hay límites de plan que leer.
    static func parseCredentials(_ data: Data, now: Date) -> CredentialsResult {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tokens = root["tokens"] as? [String: Any],
              let token = tokens["access_token"] as? String, !token.isEmpty else { return .failure(.noCredentials) }
        if let expires = jwtExpiry(token), expires < now.addingTimeInterval(30) { return .failure(.tokenExpired) }
        return .success(Credentials(accessToken: token, accountID: tokens["account_id"] as? String))
    }

    /// La fecha de caducidad (`exp`) de un JWT, sin verificar nada: solo para no gastar una consulta
    /// con un token que ya no sirve.
    static func jwtExpiry(_ token: String) -> Date? {
        let parts = token.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        var payload = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        payload += String(repeating: "=", count: (4 - payload.count % 4) % 4)
        guard let data = Data(base64Encoded: payload),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let exp = (object["exp"] as? Double) ?? (object["exp"] as? Int).map(Double.init) else { return nil }
        return Date(timeIntervalSince1970: exp)
    }

    private static func request(_ credentials: Credentials, now: Date, log: Logger) async -> AccountLimitsOutcome {
        var request = URLRequest(url: endpoint, timeoutInterval: 15)
        request.setValue("Bearer \(credentials.accessToken)", forHTTPHeaderField: "Authorization")
        if let id = credentials.accountID { request.setValue(id, forHTTPHeaderField: "ChatGPT-Account-Id") }
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            switch code {
            case 200:
                let windows = parseWindows(data, now: now)
                return windows.isEmpty ? .failed("No limits in the response") : .limits(windows, measuredAt: now)
            case 401, 403:
                return .tokenExpired
            default:
                log.error("Usage request failed: HTTP \(code)")
                return .failed("HTTP \(code)")
            }
        } catch {
            log.error("Usage request failed: \(error.localizedDescription, privacy: .public)")
            return .failed(error.localizedDescription)
        }
    }

    /// `{"rate_limit": {"primary_window": {"used_percent": 4, "limit_window_seconds": 2592000,
    /// "reset_after_seconds": 65940, "reset_at": 1796069854}, "secondary_window": null}}`
    static func parseWindows(_ data: Data, now: Date) -> [UsageWindow] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let limits = root["rate_limit"] as? [String: Any] else { return [] }
        return ["primary_window", "secondary_window"].compactMap { key -> UsageWindow? in
            guard let window = limits[key] as? [String: Any],
                  let percent = (window["used_percent"] as? Double) ?? (window["used_percent"] as? Int).map(Double.init)
            else { return nil }
            let seconds = (window["limit_window_seconds"] as? Double) ?? (window["limit_window_seconds"] as? Int).map(Double.init)
            let minutes = seconds.map { max(1, Int(($0 / 60).rounded())) } ?? (key == "primary_window" ? 300 : 10_080)
            var reset: Date?
            if let epoch = (window["reset_at"] as? Double) ?? (window["reset_at"] as? Int).map(Double.init) {
                reset = Date(timeIntervalSince1970: epoch)
            } else if let after = (window["reset_after_seconds"] as? Double) ?? (window["reset_after_seconds"] as? Int).map(Double.init) {
                reset = now.addingTimeInterval(after)
            }
            return UsageWindow(label: UsageWindowLabel.label(minutes: minutes),
                               usedPercent: min(100, max(0, percent)), resetsAt: reset)
        }
    }
}
