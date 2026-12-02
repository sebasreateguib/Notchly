import SwiftUI

/// Lo que te queda de cada proveedor de IA (Claude, Codex, Cursor…). De cada uno se muestra su ventana
/// más corta (la de 5 horas; si el plan no tiene, la que haya): a la izquierda cuál es, a la derecha
/// cuánto queda y cuándo se reinicia, y debajo una barra a lo ancho que se vacía. La semanal y lo demás
/// se ven al tocar el proveedor (ProviderDetailView). Todo sale
/// de archivos del disco (ver `UsageReaders`); lo que un proveedor no deja ahí, no se muestra.
struct ProviderLimitsView: View {
    enum Style {
        /// Bajo la lista de sesiones: un medidor por proveedor con límites, uno al lado del otro.
        case compact
        /// Cuando no hay sesiones y sobra espacio: uno por proveedor, todos los proveedores.
        case roomy
    }

    let usage: ProviderUsageService
    let style: Style
    /// Se tocó un proveedor: se abre su detalle (ProviderDetailView).
    var onSelect: (AgentKind) -> Void = { _ in }

    var body: some View {
        // El reinicio se cuenta hacia atrás: se repinta cada medio minuto.
        TimelineView(.periodic(from: .now, by: 30)) { _ in
            VStack(alignment: .leading, spacing: 12) {
                if !usage.hasLoaded {
                    note("Reading your limits…")
                } else {
                    switch style {
                    case .compact:
                        let withLimits = usage.providers.compactMap { provider in
                            Self.primary(of: provider).map { (provider: provider, window: $0) }
                        }
                        if withLimits.count == 1, let only = withLimits.first {
                            // Uno solo: a lo ancho, como «5-hour window … 62% left · resets in 2h 13m».
                            ProviderButton(agent: only.provider.agent, action: onSelect) {
                                LimitMeter(provider: only.provider, window: only.window, density: .full)
                            }
                        } else if !withLimits.isEmpty {
                            // Varios: en columnas, cada uno con su nombre y su barra.
                            HStack(alignment: .top, spacing: 16) {
                                ForEach(withLimits, id: \.provider.id) { item in
                                    ProviderButton(agent: item.provider.agent, action: onSelect) {
                                        LimitMeter(provider: item.provider, window: item.window,
                                                   density: withLimits.count == 2 ? .column : .narrow)
                                    }
                                }
                            }
                        } else if let missing = usage.providers.first(where: { $0.limits == .needsConnection || $0.limitsNote != nil }) {
                            note("\(missing.agent.displayName): \(LimitStyle.missingText(missing))")
                        } else {
                            note(usage.providers.isEmpty ? "No AI providers found on this Mac." : "No limits to show yet.")
                        }
                    case .roomy:
                        if usage.providers.isEmpty {
                            note("No AI providers found on this Mac.")
                        } else {
                            ForEach(usage.providers) { provider in
                                ProviderButton(agent: provider.agent, action: onSelect) {
                                    if let window = Self.primary(of: provider) {
                                        LimitMeter(provider: provider, window: window, density: .named)
                                    } else {
                                        MissingLimits(provider: provider)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 2)
        }
    }

    /// La ventana más corta de un proveedor: la de 5 horas (o la única que tenga su plan).
    static func primary(of provider: ProviderUsage) -> UsageWindow? {
        provider.windows.min { $0.minutes < $1.minutes }
    }

    /// De todos los proveedores, la ventana más corta con menos margen (el % del encabezado).
    static func tightestPrimary(in providers: [ProviderUsage]) -> (provider: ProviderUsage, window: UsageWindow)? {
        providers
            .compactMap { provider in primary(of: provider).map { (provider: provider, window: $0) } }
            .min { $0.window.left < $1.window.left }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.white.opacity(0.4))
            .lineLimit(1)
    }
}

/// Hace tocable lo de un proveedor: al pasar el cursor se enmarca con un fondo tenue, y al tocarlo se abre
/// su detalle. El fondo sobresale por fuera del contenido para no moverlo de su sitio.
private struct ProviderButton<Content: View>: View {
    let agent: AgentKind
    let action: (AgentKind) -> Void
    @ViewBuilder let content: Content
    @State private var hovering = false

    var body: some View {
        Button { action(agent) } label: {
            content
                .padding(.horizontal, 5)
                .padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(.white.opacity(hovering ? 0.07 : 0)))
                .padding(.horizontal, -5)
                .padding(.vertical, -3)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.smooth(duration: 0.15), value: hovering)
    }
}

extension UsageWindow {
    /// Cuánto queda, de 0 a 100. Si ya se reinició desde que se midió, queda entero.
    var left: Int { hasReset() ? 100 : max(0, 100 - Int(usedPercent.rounded())) }

    /// Cuánto dura, según la etiqueta («5h» → 300, «7d» → 10 080).
    var minutes: Int {
        guard let unit = label.last, let number = Int(label.dropLast()) else { return .max }
        switch unit {
        case "m": return number
        case "h": return number * 60
        case "d": return number * 1440
        default: return .max
        }
    }
}

/// Un límite: cuál es a la izquierda, cuánto queda y cuándo se reinicia a la derecha, y una barra a lo
/// ancho con lo que queda.
private struct LimitMeter: View {
    enum Density {
        /// «5-hour window … 62% left · resets in 2h 13m» (un solo proveedor).
        case full
        /// «Codex · 5-hour window … 62% left · resets in 2h 13m» (sin sesiones, uno por fila).
        case named
        /// «Codex · 5h … 62% · 2h 13m» (dos proveedores, en columnas).
        case column
        /// «Codex … 62%» y «week … 40%» (tres o más; el reinicio queda en la ayuda).
        case narrow
    }

    let provider: ProviderUsage
    let window: UsageWindow
    let density: Density

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // La ventana más corta: cuánto queda, cuándo se reinicia y una barra gruesa.
            line(title: title, value: value(window), reset: reset(window), size: 11, tint: LimitStyle.textTint(window.left))
            bar(left: window.left, height: 4, fill: LimitStyle.barTint(window.left), track: 0.1)
                .padding(.top, 5)
        }
        .help(helpText)
    }

    private func line(title: String, value: String, reset: String, size: CGFloat, tint: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(title)
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(.white.opacity(0.4))
                .lineLimit(1)
            Spacer(minLength: 4)
            (Text(value)
                .font(.system(size: size, weight: .semibold).monospacedDigit())
                .foregroundStyle(tint)
             + Text(reset)
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(.white.opacity(0.4)))
                .lineLimit(1)
                .fixedSize()
        }
    }

    private func bar(left: Int, height: CGFloat, fill: Color, track: Double) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(track))
                Capsule()
                    .fill(fill)
                    .frame(width: max(height, proxy.size.width * Double(left) / 100))
            }
        }
        .frame(height: height)
        .animation(.smooth(duration: 0.4), value: left)
    }

    private var wide: Bool { density == .full || density == .named }

    private var title: String {
        let name = provider.agent.displayName
        switch density {
        case .full: return LimitStyle.windowName(window.label)
        case .named: return "\(name) · \(LimitStyle.windowName(window.label))"
        case .column: return "\(name) · \(window.label)"
        case .narrow: return name
        }
    }

    /// «62% left» a lo ancho, «62%» en columnas.
    private func value(_ window: UsageWindow) -> String {
        wide ? "\(window.left)% left" : "\(window.left)%"
    }

    /// « · resets in 2h 13m» a lo ancho, « · 2h13m» en columnas, nada en las angostas.
    private func reset(_ window: UsageWindow) -> String {
        let text: String
        switch density {
        case .full, .named: text = LimitFormat.reset(window, compact: false)
        case .column: text = LimitFormat.reset(window, compact: true)
        case .narrow: text = ""
        }
        return text.isEmpty ? "" : " · \(text)"
    }

    private var helpText: String {
        let windows = provider.windows.sorted { $0.minutes < $1.minutes }.map { window in
            let reset = LimitFormat.reset(window, compact: false)
            return "\(LimitStyle.windowName(window.label)): \(window.left)% left" + (reset.isEmpty ? "" : ", \(reset)")
        }
        var lines = [provider.agent.displayName] + windows
        if let staleness { lines.append("Measured \(staleness) ago") }
        return lines.joined(separator: "\n")
    }

    /// Cuánto hace que se midieron los límites, si ya no están frescos.
    private var staleness: String? {
        guard let measured = provider.windowsMeasuredAt else { return nil }
        let seconds = Date().timeIntervalSince(measured)
        guard seconds > 10 * 60 else { return nil }
        return LimitFormat.age(seconds)
    }
}

/// Un proveedor sin límites que mostrar: su nombre y por qué, con lo que hiciste esta semana.
private struct MissingLimits: View {
    let provider: ProviderUsage

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(provider.agent.displayName)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.4))
            Spacer(minLength: 4)
            Text(LimitStyle.missingText(provider))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.4))
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .help(LimitStyle.activityLine(provider))
    }
}

enum LimitStyle {
    /// «5h» → «5-hour window», «7d» → «Weekly window».
    static func windowName(_ label: String) -> String {
        if label == "7d" { return "Weekly window" }
        guard let unit = label.last, let number = Int(label.dropLast()) else { return "\(label) window" }
        switch unit {
        case "m": return "\(number)-minute window"
        case "h": return "\(number)-hour window"
        case "d": return "\(number)-day window"
        default: return "\(label) window"
        }
    }

    /// El texto del porcentaje: blanco mientras sobra, amarillo cuando queda poco y rojo casi al tope.
    static func textTint(_ left: Int) -> Color {
        switch left {
        case ..<10: Color(red: 1, green: 0.42, blue: 0.36)
        case ..<30: Color(red: 1, green: 0.84, blue: 0.4)
        default: .white
        }
    }

    /// La barra: blanca mientras sobra, con los mismos avisos de color.
    static func barTint(_ left: Int) -> Color {
        left < 30 ? textTint(left) : .white.opacity(0.92)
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

    /// 1 234 → «1.2K», 8 383 932 → «8.4M», 1 452 000 000 → «1.45B».
    static func compact(_ number: Int) -> String {
        switch number {
        case ..<1_000: "\(number)"
        case ..<1_000_000: String(format: "%.1fK", Double(number) / 1_000)
        case ..<1_000_000_000: String(format: "%.1fM", Double(number) / 1_000_000)
        default: String(format: "%.2fB", Double(number) / 1_000_000_000)
        }
    }

    /// 2 700 s → «45m», 11 700 s → «3h 15m»; menos de un minuto, «<1m».
    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds / 60)
        switch minutes {
        case ..<1: return "<1m"
        case ..<60: return "\(minutes)m"
        default: return minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h \(minutes % 60)m"
        }
    }
}
