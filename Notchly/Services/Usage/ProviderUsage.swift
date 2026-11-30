import Foundation

/// Un límite de uso de un proveedor (la ventana de 5 horas, la de 7 días…).
struct UsageWindow: Identifiable, Sendable, Equatable {
    /// "5h", "7d"…
    let label: String
    /// 0–100.
    let usedPercent: Double
    let resetsAt: Date?

    var id: String { label }

    /// La ventana ya se reinició desde que se midió: el número guardado ya no vale.
    func hasReset(at now: Date = .now) -> Bool {
        resetsAt.map { $0 <= now } ?? false
    }
}

/// Lo que se hizo con un proveedor en un periodo, leído de los archivos locales de cada uno.
struct UsageActivity: Sendable, Equatable {
    var sessions = 0
    /// Tokens de entrada, salida y de escritura de caché. `nil`: ese proveedor no los guarda.
    var tokens: Int?
    /// Ediciones de código hechas por la IA. `nil`: ese proveedor no las cuenta.
    var edits: Int?

    var isEmpty: Bool { sessions == 0 && (tokens ?? 0) == 0 && (edits ?? 0) == 0 }
}

/// De dónde salen (o por qué faltan) los límites de uso.
enum UsageLimitsSource: Sendable, Equatable {
    /// Se leyeron de los archivos del proveedor.
    case available
    /// Claude Code solo da los límites a su statusline: falta conectarla (Ajustes → Agents).
    case needsConnection
    /// El proveedor no los deja en el disco (Cursor) o no hay datos todavía (Codex sin sesiones nuevas).
    case unavailable
}

/// Todo lo que se sabe de un proveedor de IA que la persona tiene en su Mac.
struct ProviderUsage: Identifiable, Sendable, Equatable {
    let agent: AgentKind
    var windows: [UsageWindow] = []
    /// Cuándo se midieron los límites (Claude y Codex los guardan al usarlos, no en vivo).
    var windowsMeasuredAt: Date?
    var limits: UsageLimitsSource = .unavailable
    /// Por qué faltan los límites, si se sabe (por ejemplo, el llavero denegado).
    var limitsNote: String?
    var today = UsageActivity()
    var week = UsageActivity()

    var id: AgentKind { agent }
}

/// Los proveedores que Notchly sabe leer.
enum UsageProviders {
    static let supported: [AgentKind] = [.claude, .codex, .cursor]

    private static var home: URL { FileManager.default.homeDirectoryForCurrentUser }

    /// ¿Lo tiene esta persona? Por su carpeta de datos o su app.
    static func isInstalled(_ agent: AgentKind) -> Bool {
        let fm = FileManager.default
        switch agent {
        case .claude:
            return fm.fileExists(atPath: home.appendingPathComponent(".claude").path)
        case .codex:
            return fm.fileExists(atPath: home.appendingPathComponent(".codex").path)
        case .cursor:
            return fm.fileExists(atPath: "/Applications/Cursor.app")
                || fm.fileExists(atPath: home.appendingPathComponent(".cursor").path)
        case .opencode, .antigravity:
            return false
        }
    }
}

/// Fechas y días de calendario para los periodos «hoy» y «últimos 7 días».
enum UsagePeriod {
    /// El inicio de hoy (en la zona horaria del Mac) y el de hace 6 días: hoy y los 6 anteriores.
    static func bounds(now: Date = .now, calendar: Calendar = .current) -> (today: Date, week: Date) {
        let today = calendar.startOfDay(for: now)
        let week = calendar.date(byAdding: .day, value: -6, to: today) ?? today
        return (today, week)
    }
}

/// El nombre corto de una ventana según su duración: 300 min → "5h", 10 080 min → "7d".
enum UsageWindowLabel {
    static func label(minutes: Int) -> String {
        switch minutes {
        case ..<120: "\(minutes)m"
        case ..<(48 * 60): "\(Int((Double(minutes) / 60).rounded()))h"
        default: "\(Int((Double(minutes) / 1440).rounded()))d"
        }
    }
}
