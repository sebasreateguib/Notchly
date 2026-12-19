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
    /// Los últimos 30 días en detalle (la vista del proveedor). `nil`: ese proveedor no guarda tokens.
    var insights: UsageInsights?

    var id: AgentKind { agent }
}

/// Lo que se hizo con un proveedor en los últimos 30 días: tokens por día, rachas y en qué proyectos.
/// Solo cuenta lo que hay en el disco: Claude Code borra sus transcripciones pasados unos 30 días.
struct UsageInsights: Sendable, Equatable {
    struct Day: Sendable, Equatable, Identifiable {
        let date: Date
        let tokens: Int
        var id: Date { date }
    }

    struct Share: Sendable, Equatable, Identifiable {
        let name: String
        let tokens: Int
        var id: String { name }
    }

    enum Period: String, CaseIterable, Sendable {
        case today = "Today"
        case week = "Week"
        case month = "Month"
    }

    /// Los últimos 30 días, el más viejo primero, con los días sin uso en cero.
    let days: [Day]
    /// La conversación en la que más tiempo se trabajó (sin contar las pausas largas).
    let longestChat: TimeInterval?
    /// Tokens releídos de la caché en los 30 días. Van aparte de los demás: son casi todo lo que se procesa y
    /// cuestan mucho menos. `nil`: no se cuentan para ese proveedor.
    let cacheReads: Int?
    private let shares: [Period: [Share]]

    static let length = 30

    init(days: [Day], longestChat: TimeInterval?, cacheReads: Int? = nil, shares: [Period: [Share]]) {
        self.days = days
        self.longestChat = longestChat
        self.cacheReads = cacheReads
        self.shares = shares
    }

    func projects(for period: Period) -> [Share] { shares[period] ?? [] }

    var total: Int { days.reduce(0) { $0 + $1.tokens } }
    var today: Int { days.last?.tokens ?? 0 }
    var peakDay: Int { days.map(\.tokens).max() ?? 0 }

    /// Días seguidos con uso hasta hoy (o hasta ayer, si hoy todavía no hay).
    var currentStreak: Int {
        var streak = 0
        for (index, day) in days.reversed().enumerated() {
            if day.tokens > 0 { streak += 1 } else if index > 0 { break }
        }
        return streak
    }

    var longestStreak: Int {
        var best = 0, run = 0
        for day in days {
            run = day.tokens > 0 ? run + 1 : 0
            best = max(best, run)
        }
        return best
    }

    /// - Parameters:
    ///   - tokensByDay: tokens por día (la clave es el inicio del día).
    ///   - projectsByDay: tokens por proyecto y día.
    static func make(tokensByDay: [Date: Int], projectsByDay: [Date: [String: Int]], longestChat: TimeInterval?,
                     cacheReads: Int? = nil, now: Date = .now, calendar: Calendar = .current) -> UsageInsights {
        let today = calendar.startOfDay(for: now)
        let days = (0..<length).reversed().compactMap { offset -> Day? in
            calendar.date(byAdding: .day, value: -offset, to: today).map { Day(date: $0, tokens: tokensByDay[$0] ?? 0) }
        }
        func shares(since start: Date) -> [Share] {
            var totals: [String: Int] = [:]
            for (day, projects) in projectsByDay where day >= start {
                for (name, tokens) in projects { totals[name, default: 0] += tokens }
            }
            return totals.filter { $0.value > 0 }
                .map { Share(name: $0.key, tokens: $0.value) }
                .sorted { $0.tokens != $1.tokens ? $0.tokens > $1.tokens : $0.name < $1.name }
        }
        let week = calendar.date(byAdding: .day, value: -6, to: today) ?? today
        let month = days.first?.date ?? today
        return UsageInsights(days: days, longestChat: longestChat.flatMap { $0 > 0 ? $0 : nil },
                             cacheReads: cacheReads,
                             shares: [.today: shares(since: today), .week: shares(since: week),
                                      .month: shares(since: month)])
    }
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
        case .copilot, .omp, .opencode, .antigravity:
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

    /// El inicio de hace 29 días: hoy y los 29 anteriores (los 30 días de `UsageInsights`).
    static func monthStart(now: Date = .now, calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: now)
        return calendar.date(byAdding: .day, value: -(UsageInsights.length - 1), to: today) ?? today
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
