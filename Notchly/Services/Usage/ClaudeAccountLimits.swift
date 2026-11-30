import Foundation
import Security
import os

/// Los límites de Claude (la ventana de 5 horas y la semanal) leídos de tu cuenta, que es lo único que
/// funciona cuando ya no puedes mandar mensajes (Claude Code solo da los límites mientras responde).
///
/// Es **opcional y empieza apagado** (Ajustes → Agents → Usage). Al activarlo:
/// 1. Lee del llavero la credencial que Claude Code ya guardó (`Claude Code-credentials`). macOS te
///    pide permiso la primera vez.
/// 2. Pregunta a `api.anthropic.com/api/oauth/usage` cuánto llevas usado. Es una petición de lectura:
///    no manda mensajes ni cambia nada de tu cuenta. Ese endpoint no está documentado y puede cambiar;
///    si falla, Notchly sigue con lo que haya en el disco.
///
/// El token solo se lee, **nunca se renueva**: renovarlo desde otra app podría invalidar el de Claude
/// Code. Si caducó, se espera a que Claude Code lo renueve. No se guarda en ningún sitio. Como mucho,
/// una consulta cada 5 minutos.
/// Lo que dio consultar la cuenta de un proveedor (Claude, Codex): sus límites o por qué no hay.
enum AccountLimitsOutcome: Sendable, Equatable {
    case limits([UsageWindow], measuredAt: Date)
    /// El proveedor no ha guardado credenciales (no has iniciado sesión con tu cuenta).
    case noCredentials
    /// Dijiste que no al permiso del llavero.
    case denied
    /// El token caducó: la herramienta lo renueva la próxima vez que la uses.
    case tokenExpired
    case failed(String)

    /// Por qué no hay límites, para mostrarlo en el notch. `product`: «Claude Code», «Codex».
    func note(for product: String) -> String? {
        switch self {
        case .limits: nil
        case .noCredentials: "Sign in to \(product) to read your limits"
        case .denied: "Keychain access denied"
        case .tokenExpired: "Open \(product) once to refresh access"
        case .failed: "Couldn't reach your \(product) account"
        }
    }
}

actor ClaudeAccountLimits {
    static let shared = ClaudeAccountLimits()

    typealias Outcome = AccountLimitsOutcome

    private let log = Logger(subsystem: "com.notchly.Notchly", category: "ClaudeAccountLimits")
    private var cached: Outcome?
    private var lastAttempt: Date?

    /// Entre consultas. Si dijiste que no al llavero, se espera mucho más para no insistir.
    private static let interval: TimeInterval = 5 * 60
    private static let deniedInterval: TimeInterval = 30 * 60
    private static let service = "Claude Code-credentials"
    private static let endpoint = URL(string: "https://api.anthropic.com/api/oauth/usage")!

    /// Los límites actuales: de la caché si hace poco que se consultó, si no de la cuenta.
    func fetch(now: Date = .now) async -> Outcome {
        if let cached, let lastAttempt {
            let wait = cached == .denied ? Self.deniedInterval : Self.interval
            if now.timeIntervalSince(lastAttempt) < wait { return cached }
        }
        let outcome = await load(now: now)
        lastAttempt = now
        // Un fallo pasajero no borra los últimos límites buenos (se verán como «medido hace…»).
        if case .failed = outcome, case .limits? = cached {
            return cached ?? outcome
        }
        cached = outcome
        return outcome
    }

    /// Tras cambiar el interruptor o conectarte de nuevo: la próxima vez consulta sin esperar.
    func reset() {
        cached = nil
        lastAttempt = nil
    }

    // MARK: - Consulta

    private func load(now: Date) async -> Outcome {
        switch Self.readToken(now: now) {
        case .failure(let outcome): return outcome
        case .success(let token): return await Self.request(token: token, now: now, log: log)
        }
    }

    enum TokenResult {
        case success(String)
        case failure(Outcome)
    }

    private static func readToken(now: Date) -> TokenResult {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        switch status {
        case errSecSuccess: break
        case errSecItemNotFound: return .failure(.noCredentials)
        case errSecUserCanceled, errSecAuthFailed, errSecInteractionNotAllowed: return .failure(.denied)
        default: return .failure(.failed("Keychain error \(status)"))
        }
        guard let data = item as? Data, let token = parseToken(data, now: now) else {
            return .failure(.noCredentials)
        }
        return token
    }

    /// `{"claudeAiOauth": {"accessToken": "…", "expiresAt": 1796006000000, …}}`
    static func parseToken(_ data: Data, now: Date) -> TokenResult? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let oauth = root["claudeAiOauth"] as? [String: Any],
              let token = oauth["accessToken"] as? String, !token.isEmpty else { return nil }
        if let expires = (oauth["expiresAt"] as? Double) ?? (oauth["expiresAt"] as? Int).map(Double.init),
           Date(timeIntervalSince1970: expires / 1000) < now.addingTimeInterval(30) {
            return .failure(.tokenExpired)
        }
        return .success(token)
    }

    private static func request(token: String, now: Date, log: Logger) async -> Outcome {
        var request = URLRequest(url: endpoint, timeoutInterval: 15)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("oauth-2025-04-01", forHTTPHeaderField: "anthropic-beta")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            switch code {
            case 200:
                let windows = parseWindows(data)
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

    /// `{"five_hour": {"utilization": 7.0, "resets_at": "2026-11-30T04:00:00.066723+00:00"}, "seven_day": {…}}`
    static func parseWindows(_ data: Data) -> [UsageWindow] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        return [("five_hour", "5h"), ("seven_day", "7d")].compactMap { key, label -> UsageWindow? in
            guard let window = root[key] as? [String: Any],
                  let percent = (window["utilization"] as? Double) ?? (window["utilization"] as? Int).map(Double.init)
            else { return nil }
            let reset = (window["resets_at"] as? String).flatMap(parseDate)
            return UsageWindow(label: label, usedPercent: min(100, max(0, percent)), resetsAt: reset)
        }
    }

    /// ISO 8601 con hasta 6 decimales de segundo («…04:00:00.066723+00:00»).
    static func parseDate(_ text: String) -> Date? {
        let trimmed = text.replacingOccurrences(of: #"(\.\d{3})\d+"#, with: "$1", options: .regularExpression)
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: trimmed) { return date }
        return ISO8601DateFormatter().date(from: trimmed)
    }
}
