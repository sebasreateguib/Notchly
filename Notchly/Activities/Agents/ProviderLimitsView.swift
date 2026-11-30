import SwiftUI

/// Lo que te queda de cada proveedor de IA (Claude, Codex, Cursor…): la ventana de 5 horas y la
/// semanal, con una barra que se vacía, el porcentaje que queda y cuándo se reinicia. Todo sale de
/// archivos del disco (ver `UsageReaders`); lo que un proveedor no deja ahí, no se muestra.
struct ProviderLimitsView: View {
    enum Style {
        /// Una línea por proveedor, bajo la lista de sesiones. Solo los que tienen límites que mostrar.
        case compact
        /// Dos líneas por proveedor, cuando no hay sesiones y sobra espacio. Todos los proveedores.
        case roomy
    }

    let usage: ProviderUsageService
    let style: Style

    var body: some View {
        // El reinicio se cuenta hacia atrás: se repinta cada medio minuto.
        TimelineView(.periodic(from: .now, by: 30)) { _ in
            VStack(alignment: .leading, spacing: style == .roomy ? 8 : 4) {
                if !usage.hasLoaded {
                    note("Reading your limits…")
                } else if shown.isEmpty {
                    note(usage.providers.isEmpty ? "No AI providers found on this Mac." : "No limits to show yet.")
                } else {
                    ForEach(shown) { provider in
                        LimitsRow(provider: provider, style: style)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var shown: [ProviderUsage] {
        switch style {
        case .roomy: usage.providers
        case .compact: usage.providers.filter { !$0.windows.isEmpty || $0.limits == .needsConnection || $0.limitsNote != nil }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.white.opacity(0.45))
    }
}

private struct LimitsRow: View {
    let provider: ProviderUsage
    let style: ProviderLimitsView.Style

    var body: some View {
        HStack(spacing: 8) {
            AgentGlyph(agent: provider.agent, state: .idle, size: style == .roomy ? 16 : 13)
                .frame(width: style == .roomy ? 20 : 16, height: style == .roomy ? 20 : 16)
            Text(provider.agent.displayName)
                .font(.system(size: style == .roomy ? 12 : 11, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .frame(width: style == .roomy ? 52 : 46, alignment: .leading)
            if provider.windows.isEmpty {
                missing
            } else {
                HStack(alignment: .top, spacing: style == .roomy ? 14 : 12) {
                    ForEach(provider.windows) { window in
                        LimitCell(window: window, style: style)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .help(staleness.map { "Measured \($0) ago" } ?? "")
    }

    /// Sin límites que mostrar: por qué, y (con espacio) lo que hiciste esta semana.
    private var missing: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(Self.missingText(provider))
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.45))
                .lineLimit(1)
            if style == .roomy {
                Text(Self.activityLine(provider))
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.32))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
    }

    /// Cuánto hace que se midieron los límites, si ya no están frescos.
    private var staleness: String? {
        guard !provider.windows.isEmpty, let measured = provider.windowsMeasuredAt else { return nil }
        let seconds = Date().timeIntervalSince(measured)
        guard seconds > 10 * 60 else { return nil }
        return LimitFormat.age(seconds)
    }

    static func missingText(_ provider: ProviderUsage) -> String {
        if let note = provider.limitsNote { return note }
        switch provider.limits {
        case .needsConnection: return "Connect in Settings → Agents"
        case .unavailable:
            return provider.agent == .cursor ? "Limits aren't stored locally" : "No limits in recent sessions"
        case .available: return ""
        }
    }

    /// «Today 2 sessions · 7d 24 sessions, 8.4M tokens».
    static func activityLine(_ provider: ProviderUsage) -> String {
        func describe(_ activity: UsageActivity) -> String? {
            var parts: [String] = []
            if activity.sessions > 0 { parts.append(activity.sessions == 1 ? "1 session" : "\(activity.sessions) sessions") }
            if let tokens = activity.tokens, tokens > 0 { parts.append("\(LimitFormat.compact(tokens)) tokens") }
            if let edits = activity.edits, edits > 0 { parts.append("\(LimitFormat.compact(edits)) edits") }
            return parts.isEmpty ? nil : parts.joined(separator: ", ")
        }
        let today = describe(provider.today)
        let week = describe(provider.week)
        switch (today, week) {
        case (nil, nil): return "No activity in the last 7 days"
        case (nil, let week?): return "Nothing today · 7d \(week)"
        case (let today?, nil): return "Today \(today)"
        case (let today?, let week?): return today == week ? "Today \(today)" : "Today \(today) · 7d \(week)"
        }
    }
}

/// Un límite: su nombre («5h», «7d»), una barra con lo que queda y el porcentaje, y cuándo se reinicia.
/// Si ya se reinició desde que se midió, el número guardado no vale: queda entero y dice «reset».
private struct LimitCell: View {
    let window: UsageWindow
    let style: ProviderLimitsView.Style

    private var expired: Bool { window.hasReset() }
    private var left: Int { expired ? 100 : max(0, 100 - Int(window.usedPercent.rounded())) }

    var body: some View {
        switch style {
        case .compact:
            HStack(spacing: 4) {
                label
                bar(width: 30)
                Text("\(left)%")
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    .foregroundStyle(tint)
                    .fixedSize()
                Text(LimitFormat.reset(window, compact: true))
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.white.opacity(0.38))
                    .fixedSize()
            }
            .fixedSize()
            .frame(minWidth: 112, alignment: .leading)
        case .roomy:
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    label
                    bar(width: 40)
                    Text("\(left)% left")
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .foregroundStyle(tint)
                        .fixedSize()
                }
                Text(LimitFormat.reset(window, compact: false))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.4))
                    .fixedSize()
            }
            .fixedSize()
            .frame(minWidth: 112, alignment: .leading)
        }
    }

    private var label: some View {
        Text(window.label)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.white.opacity(0.55))
            .fixedSize()
    }

    private func bar(width: CGFloat) -> some View {
        ZStack(alignment: .leading) {
            Capsule().fill(.white.opacity(0.14))
            Capsule().fill(tint).frame(width: width * Double(left) / 100)
        }
        .frame(width: width, height: 4)
    }

    /// Verde mientras sobra, amarillo cuando queda poco y rojo casi al tope.
    private var tint: Color {
        switch left {
        case ..<10: Color(red: 0.95, green: 0.38, blue: 0.32)
        case ..<30: .yellow
        default: Color(red: 0.30, green: 0.86, blue: 0.52)
        }
    }
}

enum LimitFormat {
    /// Cuándo se reinicia un límite: «45m», «2h 13m», «Mon 3 PM» (o con «resets in» / «resets» delante).
    static func reset(_ window: UsageWindow, compact: Bool, now: Date = .now) -> String {
        guard let reset = window.resetsAt else { return "" }
        if reset <= now { return compact ? "" : "just reset" }
        let seconds = reset.timeIntervalSince(now)
        let prefix = compact ? "" : "resets "
        switch seconds {
        case ..<3600:
            return "\(prefix)\(compact ? "" : "in ")\(max(1, Int((seconds / 60).rounded(.up))))m"
        case ..<(24 * 3600):
            let hours = Int(seconds) / 3600
            let minutes = (Int(seconds) % 3600) / 60
            let text = minutes == 0 ? "\(hours)h" : (compact ? "\(hours)h\(minutes)m" : "\(hours)h \(minutes)m")
            return "\(prefix)\(compact ? "" : "in ")\(text)"
        default:
            return prefix + reset.formatted(.dateTime.weekday(.abbreviated).hour())
        }
    }

    /// «12 min», «3 h», «2 d».
    static func age(_ seconds: TimeInterval) -> String {
        switch seconds {
        case ..<3600: "\(Int(seconds / 60)) min"
        case ..<86_400: "\(Int(seconds / 3600)) h"
        default: "\(Int(seconds / 86_400)) d"
        }
    }

    /// 1 234 → «1.2K», 8 383 932 → «8.4M».
    static func compact(_ number: Int) -> String {
        switch number {
        case ..<1_000: "\(number)"
        case ..<1_000_000: String(format: "%.1fK", Double(number) / 1_000)
        default: String(format: "%.1fM", Double(number) / 1_000_000)
        }
    }
}
