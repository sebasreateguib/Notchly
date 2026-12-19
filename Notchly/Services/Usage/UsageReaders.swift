import Foundation
import SQLite3

/// Lee, de los archivos que cada proveedor ya deja en el disco, cuánto se usó. No hace ninguna
/// conexión ni toca credenciales: si un dato no está en el disco, no se muestra. La única excepción es
/// opcional y apagada de fábrica: los límites de Claude desde tu cuenta (`ClaudeAccountLimits`).
///
/// | Proveedor | Límites (5 h, 7 d) | Actividad |
/// |---|---|---|
/// | Claude Code | `usage/claude.json`, que guarda el helper al ser statusline (ver `notchly-hook.c`) | transcripciones `~/.claude/projects` |
/// | Codex | el último `token_count` de `~/.codex/sessions` | esas mismas sesiones |
/// | Cursor | no hay | `~/.cursor/ai-tracking` (ediciones de IA) |
enum UsageReaders {
    private static var home: URL { FileManager.default.homeDirectoryForCurrentUser }

    /// Donde el helper guarda los límites de Claude Code.
    static var claudeLimitsFile: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("com.notchly.Notchly/usage/claude.json")
    }

    // MARK: - Claude Code

    /// - Parameter account: los límites de la cuenta (ver `ClaudeAccountLimits`), si se activaron. Son
    ///   los que valen cuando están; si no, los que dejó la statusline.
    static func claude(index: ClaudeTranscriptIndex, account: AccountLimitsOutcome? = nil,
                       now: Date = .now) async -> ProviderUsage {
        var usage = ProviderUsage(agent: .claude)
        let limits = claudeLimits(now: now)
        usage.windows = limits.windows
        usage.windowsMeasuredAt = limits.measuredAt
        usage.limits = limits.source
        if case .limits(let windows, let measuredAt)? = account {
            usage.windows = windows
            usage.windowsMeasuredAt = measuredAt
            usage.limits = .available
        } else if limits.windows.isEmpty, let note = account?.note(for: "Claude Code") {
            // Con la cuenta activada, «conecta la statusline» ya no es la razón.
            usage.limits = .unavailable
            usage.limitsNote = note
        }
        let snapshot = await index.snapshot(now: now)
        usage.today = snapshot.today
        usage.week = snapshot.week
        usage.insights = snapshot.insights
        return usage
    }

    /// `{"at": 1795920056, "rate_limits": {"five_hour": {"used_percentage": 62, "resets_at": 1795920600}, …}}`
    static func claudeLimits(now: Date, file: URL? = nil)
        -> (windows: [UsageWindow], measuredAt: Date?, source: UsageLimitsSource)
    {
        guard let data = try? Data(contentsOf: file ?? claudeLimitsFile),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let limits = root["rate_limits"] as? [String: Any] else { return ([], nil, .needsConnection) }
        let measuredAt = (root["at"] as? Double).map { Date(timeIntervalSince1970: $0) }
        let windows = [("five_hour", "5h"), ("seven_day", "7d")].compactMap { key, label -> UsageWindow? in
            guard let window = limits[key] as? [String: Any],
                  let percent = (window["used_percentage"] as? Double) ?? (window["used_percentage"] as? Int).map(Double.init)
            else { return nil }
            let reset = (window["resets_at"] as? Double).map { Date(timeIntervalSince1970: $0) }
            return UsageWindow(label: label, usedPercent: min(100, max(0, percent)), resetsAt: reset)
        }
        return (windows, measuredAt, windows.isEmpty ? .needsConnection : .available)
    }

    // MARK: - Codex

    /// Las sesiones de Codex están en `~/.codex/sessions/AAAA/MM/DD/rollout-….jsonl`. Su último evento
    /// `token_count` trae el total de tokens de la sesión y, en las versiones nuevas, los límites.
    /// - Parameter account: los límites de la cuenta (ver `CodexAccountLimits`), si se activaron. Son
    ///   los que valen cuando están; si no, los de la última sesión.
    static func codex(account: AccountLimitsOutcome? = nil, now: Date = .now, root: URL? = nil) -> ProviderUsage {
        var usage = ProviderUsage(agent: .codex)
        let sessions = root ?? home.appendingPathComponent(".codex/sessions")
        let calendar = Calendar.current
        let (todayStart, _) = UsagePeriod.bounds(now: now)
        var foundLimits = false

        // De hoy hacia atrás: la primera sesión con límites guardados es la medición más reciente.
        for offset in 0..<7 {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: todayStart) else { continue }
            let parts = calendar.dateComponents([.year, .month, .day], from: day)
            let folder = sessions
                .appendingPathComponent(String(format: "%04d", parts.year ?? 0))
                .appendingPathComponent(String(format: "%02d", parts.month ?? 0))
                .appendingPathComponent(String(format: "%02d", parts.day ?? 0))
            let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
                .filter { $0.pathExtension == "jsonl" }
                .sorted { $0.lastPathComponent > $1.lastPathComponent }
            for file in files {
                let tail = codexTail(of: file)
                usage.week.sessions += 1
                usage.week.tokens = (usage.week.tokens ?? 0) + (tail.tokens ?? 0)
                if offset == 0 {
                    usage.today.sessions += 1
                    usage.today.tokens = (usage.today.tokens ?? 0) + (tail.tokens ?? 0)
                }
                if !foundLimits, !tail.windows.isEmpty {
                    foundLimits = true
                    usage.windows = tail.windows
                    usage.windowsMeasuredAt = tail.measuredAt
                }
            }
        }
        usage.limits = foundLimits ? .available : .unavailable
        if case .limits(let windows, let measuredAt)? = account {
            usage.windows = windows
            usage.windowsMeasuredAt = measuredAt
            usage.limits = .available
        } else if !foundLimits, let note = account?.note(for: "Codex") {
            usage.limitsNote = note
        }
        if usage.week.sessions == 0 { usage.today.tokens = nil; usage.week.tokens = nil }
        return usage
    }

    /// Solo los límites más recientes de Codex, sin contar tokens ni sesiones: de la sesión más nueva
    /// hacia atrás, la primera que los tenga (para `UsageLimitMonitor`, que lee cada minuto).
    static func codexLatestLimits(now: Date = .now, root: URL? = nil) -> [UsageWindow] {
        let sessions = root ?? home.appendingPathComponent(".codex/sessions")
        let calendar = Calendar.current
        let (todayStart, _) = UsagePeriod.bounds(now: now)
        // Una ventana de 5 horas no viene de antes de ayer.
        for offset in 0..<2 {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: todayStart) else { continue }
            let parts = calendar.dateComponents([.year, .month, .day], from: day)
            let folder = sessions
                .appendingPathComponent(String(format: "%04d", parts.year ?? 0))
                .appendingPathComponent(String(format: "%02d", parts.month ?? 0))
                .appendingPathComponent(String(format: "%02d", parts.day ?? 0))
            let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
                .filter { $0.pathExtension == "jsonl" }
                .sorted { $0.lastPathComponent > $1.lastPathComponent }
            for file in files.prefix(5) {
                let windows = codexTail(of: file).windows
                if !windows.isEmpty { return windows }
            }
        }
        return []
    }

    /// Lo último que dice una sesión de Codex: tokens usados y límites.
    /// `token_count`: `{"info":{"total_token_usage":{"input_tokens","cached_input_tokens","output_tokens"}},
    /// "rate_limits":{"primary":{"used_percent","window_minutes","resets_at"},"secondary":{…}}}`.
    static func codexTail(of file: URL) -> (tokens: Int?, windows: [UsageWindow], measuredAt: Date?) {
        var tokens: Int?
        var windows: [UsageWindow] = []
        var measuredAt: Date?
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        for line in JSONLines.tail(of: file, bytes: 768 * 1024).reversed() {
            guard tokens == nil || windows.isEmpty,
                  line.range(of: Data("token_count".utf8)) != nil,
                  let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                  let payload = object["payload"] as? [String: Any],
                  payload["type"] as? String == "token_count" else { continue }
            let eventTime = (object["timestamp"] as? String).flatMap { formatter.date(from: $0) }

            if tokens == nil, let info = payload["info"] as? [String: Any],
               let total = info["total_token_usage"] as? [String: Any] {
                let input = total["input_tokens"] as? Int ?? 0
                let cached = total["cached_input_tokens"] as? Int ?? 0
                let output = total["output_tokens"] as? Int ?? 0
                // Lo que se leyó de la caché casi no cuesta: no se cuenta, como con Claude.
                tokens = max(0, input - cached) + output
            }
            if windows.isEmpty, let limits = payload["rate_limits"] as? [String: Any] {
                windows = ["primary", "secondary"].compactMap { key -> UsageWindow? in
                    guard let window = limits[key] as? [String: Any],
                          let percent = (window["used_percent"] as? Double) ?? (window["used_percent"] as? Int).map(Double.init)
                    else { return nil }
                    let minutes = window["window_minutes"] as? Int ?? (key == "primary" ? 300 : 10_080)
                    var reset: Date?
                    if let epoch = window["resets_at"] as? Double {
                        reset = Date(timeIntervalSince1970: epoch)
                    } else if let seconds = window["resets_in_seconds"] as? Double, let eventTime {
                        reset = eventTime.addingTimeInterval(seconds)
                    }
                    return UsageWindow(label: UsageWindowLabel.label(minutes: minutes),
                                       usedPercent: min(100, max(0, percent)), resetsAt: reset)
                }
                if !windows.isEmpty { measuredAt = eventTime }
            }
        }
        return (tokens, windows, measuredAt)
    }

    // MARK: - Cursor

    /// Cursor no deja sus límites en el disco. Sí cuenta las ediciones que hizo la IA, con su fecha
    /// (`ai_code_hashes`), y de qué conversación vienen.
    static func cursor(now: Date = .now, database: URL? = nil) -> ProviderUsage {
        var usage = ProviderUsage(agent: .cursor)
        usage.limits = .unavailable
        let path = (database ?? home.appendingPathComponent(".cursor/ai-tracking/ai-code-tracking.db")).path
        guard FileManager.default.fileExists(atPath: path) else { return usage }
        var db: OpaquePointer?
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else {
            sqlite3_close(db)
            return usage
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 500)

        let (today, week) = UsagePeriod.bounds(now: now)
        func count(since date: Date) -> UsageActivity {
            var statement: OpaquePointer?
            let sql = "SELECT COUNT(*), COUNT(DISTINCT conversationId) FROM ai_code_hashes WHERE createdAt >= ?"
            guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return UsageActivity() }
            defer { sqlite3_finalize(statement) }
            sqlite3_bind_int64(statement, 1, Int64(date.timeIntervalSince1970 * 1000))
            guard sqlite3_step(statement) == SQLITE_ROW else { return UsageActivity() }
            return UsageActivity(sessions: Int(sqlite3_column_int64(statement, 1)), tokens: nil,
                                 edits: Int(sqlite3_column_int64(statement, 0)))
        }
        usage.today = count(since: today)
        usage.week = count(since: week)
        return usage
    }
}

// MARK: - Líneas de un .jsonl

enum JSONLines {
    /// Llama a `body` con cada línea completa desde `offset` y devuelve dónde quedó (el final de la
    /// última línea completa): la próxima vez se sigue desde ahí, sin releer lo que ya se leyó.
    static func forEachLine(in file: URL, from offset: UInt64, _ body: (Data) -> Void) -> UInt64 {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return offset }
        defer { try? handle.close() }
        var position = offset
        do { try handle.seek(toOffset: offset) } catch { return offset }
        var carry = Data()
        while let chunk = try? handle.read(upToCount: 4 << 20), !chunk.isEmpty {
            carry.append(chunk)
            var start = carry.startIndex
            while let newline = carry[start...].firstIndex(of: 0x0A) {
                body(carry[start..<newline])
                start = carry.index(after: newline)
            }
            position += UInt64(start - carry.startIndex)
            carry = Data(carry[start...])
        }
        return position
    }

    /// Las líneas completas de los últimos `bytes` del archivo (la primera, cortada, se descarta).
    static func tail(of file: URL, bytes: Int) -> [Data] {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return [] }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd() else { return [] }
        let start = size > UInt64(bytes) ? size - UInt64(bytes) : 0
        guard (try? handle.seek(toOffset: start)) != nil, let data = try? handle.readToEnd() else { return [] }
        var lines = data.split(separator: 0x0A, omittingEmptySubsequences: true).map { Data($0) }
        if start > 0, !lines.isEmpty { lines.removeFirst() }
        return lines
    }
}

// MARK: - Transcripciones de Claude Code

/// Cuenta lo que se usó de Claude Code sumando los mensajes de `~/.claude/projects/**/*.jsonl`.
/// Son cientos de MB, así que se leen una sola vez y después solo lo que se agregó (recuerda hasta
/// dónde llegó en cada archivo). Cada mensaje cuenta una vez aunque aparezca en varias sesiones
/// (al retomar una conversación se copia su historia). Guarda los últimos 30 días: Claude Code borra
/// sus transcripciones pasado ese tiempo.
actor ClaudeTranscriptIndex {
    struct Snapshot: Sendable {
        let today: UsageActivity
        let week: UsageActivity
        let insights: UsageInsights
    }

    private var offsets: [String: UInt64] = [:]
    private var seen: Set<String> = []
    private var tokensByDay: [Date: Int] = [:]
    private var cacheReadsByDay: [Date: Int] = [:]
    private var sessionsByDay: [Date: Set<String>] = [:]
    private var projectsByDay: [Date: [String: Int]] = [:]
    /// Por conversación (archivo): cuánto se trabajó en ella y cuándo fue su último mensaje.
    private var activeSeconds: [String: TimeInterval] = [:]
    private var lastMessage: [String: Date] = [:]
    private let timestamps: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
    private static let marker = Data("\"output_tokens\"".utf8)
    /// Una pausa más larga que esto no cuenta como tiempo de la conversación.
    private static let longestGap: TimeInterval = 30 * 60

    private let root: URL

    init(root: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")) {
        self.root = root
    }

    func snapshot(now: Date = .now) -> Snapshot {
        let (todayStart, weekStart) = UsagePeriod.bounds(now: now)
        let monthStart = UsagePeriod.monthStart(now: now)
        scan(since: monthStart)

        func total(from start: Date) -> UsageActivity {
            var sessions = Set<String>()
            var tokens = 0
            for (day, count) in tokensByDay where day >= start {
                tokens += count
                sessions.formUnion(sessionsByDay[day] ?? [])
            }
            return UsageActivity(sessions: sessions.count, tokens: tokens, edits: nil)
        }
        // Días que ya salieron de los 30: se sueltan.
        tokensByDay = tokensByDay.filter { $0.key >= monthStart }
        cacheReadsByDay = cacheReadsByDay.filter { $0.key >= monthStart }
        sessionsByDay = sessionsByDay.filter { $0.key >= monthStart }
        projectsByDay = projectsByDay.filter { $0.key >= monthStart }
        let insights = UsageInsights.make(tokensByDay: tokensByDay, projectsByDay: projectsByDay,
                                          longestChat: activeSeconds.values.max(),
                                          cacheReads: cacheReadsByDay.values.reduce(0, +), now: now)
        return Snapshot(today: total(from: todayStart), week: total(from: weekStart), insights: insights)
    }

    private func scan(since monthStart: Date) {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]
        guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys,
                                                              options: [.skipsHiddenFiles]) else { return }
        for case let file as URL in enumerator where file.pathExtension == "jsonl" {
            guard let values = try? file.resourceValues(forKeys: Set(keys)), values.isRegularFile == true,
                  let modified = values.contentModificationDate, modified >= monthStart,
                  let size = values.fileSize else { continue }
            var offset = offsets[file.path] ?? 0
            if UInt64(size) < offset { offset = 0 }  // el archivo se rehízo
            guard UInt64(size) > offset else { continue }
            offsets[file.path] = JSONLines.forEachLine(in: file, from: offset) { line in
                ingest(line, file: file.path, monthStart: monthStart)
            }
        }
    }

    private func ingest(_ line: Data, file: String, monthStart: Date) {
        guard line.range(of: Self.marker) != nil,
              let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              object["type"] as? String == "assistant",
              let message = object["message"] as? [String: Any],
              let usage = message["usage"] as? [String: Any],
              let stamp = object["timestamp"] as? String, let date = timestamps.date(from: stamp),
              date >= monthStart else { return }

        if let id = message["id"] as? String {
            let request = object["requestId"] as? String ?? ""
            guard seen.insert("\(id)|\(request)").inserted else { return }
        }
        // Lo que se leyó de la caché se cuenta aparte: es lo que más pesa y casi no cuesta.
        let tokens = (usage["input_tokens"] as? Int ?? 0)
            + (usage["output_tokens"] as? Int ?? 0)
            + (usage["cache_creation_input_tokens"] as? Int ?? 0)
        // Los mensajes del sistema («No response requested») no gastan nada: no son una sesión.
        guard tokens > 0 else { return }
        let day = Calendar.current.startOfDay(for: date)
        tokensByDay[day, default: 0] += tokens
        cacheReadsByDay[day, default: 0] += usage["cache_read_input_tokens"] as? Int ?? 0
        sessionsByDay[day, default: []].insert(file)

        let project = (object["cwd"] as? String).map { URL(fileURLWithPath: $0).lastPathComponent } ?? ""
        projectsByDay[day, default: [:]][project.isEmpty ? "Other" : project, default: 0] += tokens

        if let previous = lastMessage[file], date > previous {
            let gap = date.timeIntervalSince(previous)
            if gap <= Self.longestGap { activeSeconds[file, default: 0] += gap }
        }
        lastMessage[file] = max(lastMessage[file] ?? date, date)
    }
}

// MARK: - Sesiones de Codex

/// Lo mismo para Codex: los últimos 30 días de `~/.codex/sessions`. Cada sesión se lee una vez y se
/// recuerda mientras el archivo no cambie.
actor CodexSessionIndex {
    private struct Entry {
        let modified: Date
        let tokens: Int
        let project: String
        let start: Date
        let end: Date
    }

    private var entries: [String: Entry] = [:]
    private let root: URL

    init(root: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/sessions")) {
        self.root = root
    }

    /// `nil` si no hay ninguna sesión con tokens en los últimos 30 días.
    func insights(now: Date = .now) -> UsageInsights? {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        var tokensByDay: [Date: Int] = [:]
        var projectsByDay: [Date: [String: Int]] = [:]
        var longest: TimeInterval = 0
        var found = false
        var alive = Set<String>()

        for offset in 0..<UsageInsights.length {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { continue }
            let parts = calendar.dateComponents([.year, .month, .day], from: day)
            let folder = root
                .appendingPathComponent(String(format: "%04d", parts.year ?? 0))
                .appendingPathComponent(String(format: "%02d", parts.month ?? 0))
                .appendingPathComponent(String(format: "%02d", parts.day ?? 0))
            let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
                .filter { $0.pathExtension == "jsonl" }
            for file in files {
                let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?
                    .contentModificationDate ?? .distantPast
                let entry: Entry
                if let cached = entries[file.path], cached.modified == modified {
                    entry = cached
                } else {
                    entry = Self.read(file, modified: modified)
                    entries[file.path] = entry
                }
                alive.insert(file.path)
                found = true
                tokensByDay[day, default: 0] += entry.tokens
                projectsByDay[day, default: [:]][entry.project, default: 0] += entry.tokens
                longest = max(longest, entry.end.timeIntervalSince(entry.start))
            }
        }
        entries = entries.filter { alive.contains($0.key) }
        // Sesiones sin conteo de tokens (de otras herramientas): no hay nada que graficar.
        guard found, tokensByDay.values.contains(where: { $0 > 0 }) else { return nil }
        return UsageInsights.make(tokensByDay: tokensByDay, projectsByDay: projectsByDay, longestChat: longest, now: now)
    }

    /// Los tokens salen del final del archivo; el proyecto y cuándo empezó, de su primera línea
    /// (`session_meta`: `{"timestamp": …, "payload": {"cwd": …}}`).
    private static func read(_ file: URL, modified: Date) -> Entry {
        let tokens = UsageReaders.codexTail(of: file).tokens ?? 0
        var project = "Other"
        var start = modified
        if let handle = try? FileHandle(forReadingFrom: file) {
            defer { try? handle.close() }
            if let head = try? handle.read(upToCount: 256 * 1024),
               let first = head.split(separator: 0x0A, maxSplits: 1, omittingEmptySubsequences: true).first,
               let object = try? JSONSerialization.jsonObject(with: Data(first)) as? [String: Any] {
                let payload = object["payload"] as? [String: Any]
                if let cwd = payload?["cwd"] as? String, !URL(fileURLWithPath: cwd).lastPathComponent.isEmpty {
                    project = URL(fileURLWithPath: cwd).lastPathComponent
                }
                let formatter = ISO8601DateFormatter()
                formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                if let stamp = (payload?["timestamp"] as? String) ?? (object["timestamp"] as? String),
                   let date = formatter.date(from: stamp) {
                    start = date
                }
            }
        }
        return Entry(modified: modified, tokens: tokens, project: project, start: min(start, modified), end: modified)
    }
}
