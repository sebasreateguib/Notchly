import SwiftUI

/// Todo lo de un proveedor de IA, al tocarlo en los límites de la vista general de agentes. El notch
/// abierto crece para que quepa (`NotchGeometry.agentsExpandedSize`).
/// - Izquierda: los límites (la sesión de 5 horas y la semanal, con su barra) y las estadísticas de los
///   últimos 30 días: tokens, lo releído de la caché, el mejor día, la conversación más larga y las rachas.
/// - Derecha: los tokens de cada día en una gráfica y, por hoy, la semana o el mes, en qué proyectos se
///   fueron.
/// Todo sale de archivos del disco (ver `UsageReaders`): lo que un proveedor no guarda, no se muestra.
struct ProviderDetailView: View {
    let provider: ProviderUsage
    let usage: ProviderUsageService
    let onBack: () -> Void

    @State private var period: UsageInsights.Period = .today
    @State private var hoveredDay: UsageInsights.Day?

    /// Proyectos que caben en la lista.
    private static let visibleProjects = 4

    private var agent: AgentKind { provider.agent }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            header
            HStack(alignment: .top, spacing: 24) {
                leftColumn
                    .frame(width: 228)
                rightColumn
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // Se actualiza mientras se mira: Claude y Codex guardan los límites al usarse.
        .task {
            while !Task.isCancelled {
                usage.refresh()
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    // MARK: - Encabezado

    private var header: some View {
        HStack(spacing: 8) {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(width: 18, height: 18)
                    .background(Circle().fill(.white.opacity(0.12)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Back to agents")
            AgentGlyph(agent: agent, state: .idle, size: 18)
            Text("\(agent.displayName) Usage")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
            Spacer(minLength: 4)
            if usage.isLoading {
                ProgressView().controlSize(.mini).scaleEffect(0.7)
            }
            if let stale = staleness {
                Text("Limits measured \(stale) ago")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.35))
            }
        }
    }

    /// Cuánto hace que se midieron los límites, si ya no están frescos.
    private var staleness: String? {
        guard let measured = provider.windowsMeasuredAt else { return nil }
        let seconds = Date().timeIntervalSince(measured)
        return seconds > 10 * 60 ? LimitFormat.age(seconds) : nil
    }

    // MARK: - Izquierda: límites y estadísticas

    private var leftColumn: some View {
        VStack(alignment: .leading, spacing: 9) {
            // El reinicio se cuenta hacia atrás: se repinta cada medio minuto.
            TimelineView(.periodic(from: .now, by: 30)) { _ in
                VStack(alignment: .leading, spacing: 9) {
                    let windows = Array(provider.windows.sorted { $0.minutes < $1.minutes }.prefix(2))
                    if windows.isEmpty {
                        Text(LimitStyle.missingText(provider))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.4))
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        ForEach(windows) { window in
                            WindowBlock(title: title(for: window), window: window)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            let rows = statRows
            if !rows.isEmpty {
                Rectangle().fill(.white.opacity(0.08)).frame(height: 1)
                VStack(spacing: 4) {
                    ForEach(rows, id: \.title) { row in
                        HStack {
                            Text(row.title)
                                .foregroundStyle(.white.opacity(0.45))
                            Spacer(minLength: 4)
                            Text(row.value)
                                .foregroundStyle(.white.opacity(0.92))
                                .monospacedDigit()
                        }
                        .font(.system(size: 10.5, weight: .medium))
                        .lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    /// «Current session» para la de 5 horas; la semanal es «All models» en Claude y «Weekly» en los demás.
    private func title(for window: UsageWindow) -> String {
        switch window.label {
        case "5h": "Current session"
        case "7d": agent == .claude ? "All models" : "Weekly"
        default: LimitStyle.windowName(window.label)
        }
    }

    private var statRows: [(title: String, value: String)] {
        guard let insights = provider.insights else { return [] }
        var rows = [("30-day tokens", LimitFormat.compact(insights.total))]
        if let reads = insights.cacheReads { rows.append(("Cache reads", LimitFormat.compact(reads))) }
        rows.append(("Today", LimitFormat.compact(insights.today)))
        rows.append(("Peak day", LimitFormat.compact(insights.peakDay)))
        if let longest = insights.longestChat { rows.append(("Longest chat", LimitFormat.duration(longest))) }
        rows.append(("Current streak", "\(insights.currentStreak)d"))
        rows.append(("Longest streak", "\(insights.longestStreak)d"))
        return rows
    }

    // MARK: - Derecha: gráfica y proyectos

    @ViewBuilder
    private var rightColumn: some View {
        if let insights = provider.insights {
            VStack(alignment: .leading, spacing: 8) {
                chartHeader(insights)
                DailyChart(days: insights.days, tint: agent.color, hovered: $hoveredDay)
                    .frame(height: 62)
                periodPicker
                projects(insights)
                Spacer(minLength: 0)
            }
        } else if !usage.hasLoaded || usage.isLoading && provider.today.isEmpty && provider.week.isEmpty {
            note("Reading your history…")
        } else {
            activity
        }
    }

    private func chartHeader(_ insights: UsageInsights) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(hoveredDay.map { $0.date.formatted(.dateTime.month(.abbreviated).day()) } ?? "Daily tokens")
                .foregroundStyle(.white.opacity(0.45))
            Spacer(minLength: 4)
            Text(hoveredDay.map { LimitFormat.compact($0.tokens) } ?? "Last 30 days")
                .foregroundStyle(hoveredDay == nil ? .white.opacity(0.35) : .white.opacity(0.92))
                .monospacedDigit()
        }
        .font(.system(size: 10.5, weight: .medium))
        .lineLimit(1)
        .animation(nil, value: hoveredDay)
    }

    private var periodPicker: some View {
        HStack(spacing: 4) {
            ForEach(UsageInsights.Period.allCases, id: \.self) { option in
                Button {
                    withAnimation(.smooth(duration: 0.2)) { period = option }
                } label: {
                    Text(option.rawValue)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(period == option ? 0.95 : 0.4))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2.5)
                        .background(Capsule().fill(.white.opacity(period == option ? 0.14 : 0)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private func projects(_ insights: UsageInsights) -> some View {
        let shares = insights.projects(for: period)
        let total = max(1, shares.reduce(0) { $0 + $1.tokens })
        VStack(spacing: 3) {
            if shares.isEmpty {
                Text("No activity")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.35))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 6)
            }
            ForEach(shares.prefix(Self.visibleProjects)) { share in
                ProjectRow(share: share, fraction: Double(share.tokens) / Double(total), tint: agent.color)
            }
            if shares.count > Self.visibleProjects {
                Text("and \(shares.count - Self.visibleProjects) more")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.35))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 6)
            }
        }
        .animation(.smooth(duration: 0.2), value: period)
    }

    /// Los proveedores que no guardan tokens (Cursor): lo que sí hay, sesiones y ediciones.
    private var activity: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Activity")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.45))
            activityRow("Today", provider.today)
            activityRow("Last 7 days", provider.week)
            if agent == .cursor {
                note("Cursor doesn't store token counts or limits locally.")
                    .padding(.top, 4)
            }
            Spacer(minLength: 0)
        }
    }

    private func activityRow(_ title: String, _ activity: UsageActivity) -> some View {
        var parts: [String] = []
        if activity.sessions > 0 { parts.append(activity.sessions == 1 ? "1 session" : "\(activity.sessions) sessions") }
        if let tokens = activity.tokens, tokens > 0 { parts.append("\(LimitFormat.compact(tokens)) tokens") }
        if let edits = activity.edits, edits > 0 { parts.append("\(LimitFormat.compact(edits)) edits") }
        return HStack {
            Text(title).foregroundStyle(.white.opacity(0.45))
            Spacer(minLength: 4)
            Text(parts.isEmpty ? "None" : parts.joined(separator: " · "))
                .foregroundStyle(.white.opacity(parts.isEmpty ? 0.35 : 0.92))
        }
        .font(.system(size: 10.5, weight: .medium))
        .lineLimit(1)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(.white.opacity(0.35))
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Piezas

/// Un límite: cómo se llama y cuándo se reinicia, una barra con lo que queda y cuánto se usó.
private struct WindowBlock: View {
    let title: String
    let window: UsageWindow

    var body: some View {
        let left = window.left
        let tint = LimitStyle.barTint(left)
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                Spacer(minLength: 4)
                Text(reset)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.4))
            }
            .lineLimit(1)
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.1))
                    Capsule()
                        .fill(tint)
                        .frame(width: max(4, proxy.size.width * Double(left) / 100))
                }
            }
            .frame(height: 4)
            .animation(.smooth(duration: 0.4), value: left)
            HStack(spacing: 0) {
                Text("\(100 - left)% used")
                    .foregroundStyle(.white.opacity(0.45))
                Text(" · ")
                    .foregroundStyle(.white.opacity(0.25))
                Text("\(left)% left")
                    .foregroundStyle(left < 30 ? LimitStyle.textTint(left) : .white.opacity(0.9))
            }
            .font(.system(size: 10, weight: .medium).monospacedDigit())
        }
    }

    /// «Resets in 2h 32m», «Resets Mon 12 PM».
    private var reset: String {
        let text = LimitFormat.reset(window, compact: false)
        return text.isEmpty ? "" : text.prefix(1).uppercased() + text.dropFirst()
    }
}

/// Los tokens de cada día en barras. Hoy va con el color del proveedor; al pasar el cursor por una barra,
/// el encabezado dice qué día es y cuántos tokens.
private struct DailyChart: View {
    let days: [UsageInsights.Day]
    let tint: Color
    @Binding var hovered: UsageInsights.Day?

    var body: some View {
        let peak = max(1, days.map(\.tokens).max() ?? 1)
        GeometryReader { proxy in
            let gap: CGFloat = 2.5
            let width = max(1, (proxy.size.width - gap * CGFloat(days.count - 1)) / CGFloat(days.count))
            HStack(alignment: .bottom, spacing: gap) {
                ForEach(Array(days.enumerated()), id: \.element.id) { index, day in
                    let isToday = index == days.count - 1
                    let isHovered = hovered?.id == day.id
                    ZStack(alignment: .bottom) {
                        Color.clear
                        UnevenRoundedRectangle(topLeadingRadius: 1.5, bottomLeadingRadius: 0,
                                               bottomTrailingRadius: 0, topTrailingRadius: 1.5)
                            .fill(color(isToday: isToday, isHovered: isHovered, hasData: day.tokens > 0))
                            .frame(height: max(2, proxy.size.height * Double(day.tokens) / Double(peak)))
                    }
                    .frame(width: width)
                    .contentShape(Rectangle())
                    .onHover { inside in
                        if inside { hovered = day } else if hovered?.id == day.id { hovered = nil }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
        .animation(.smooth(duration: 0.15), value: hovered?.id)
    }

    private func color(isToday: Bool, isHovered: Bool, hasData: Bool) -> Color {
        if isHovered { return .white.opacity(0.9) }
        if isToday { return tint }
        return .white.opacity(hasData ? 0.3 : 0.1)
    }
}

/// Un proyecto: su nombre, cuánto pesa dentro del periodo (una barra tenue de fondo) y su porcentaje.
private struct ProjectRow: View {
    let share: UsageInsights.Share
    let fraction: Double
    let tint: Color

    /// «91%»; lo que pesa menos de uno, «<1%».
    private var percent: String {
        let value = Int((fraction * 100).rounded())
        return value == 0 && share.tokens > 0 ? "<1%" : "\(value)%"
    }

    var body: some View {
        HStack(spacing: 6) {
            Text(share.name)
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 4)
            Text(LimitFormat.compact(share.tokens))
                .foregroundStyle(.white.opacity(0.4))
            Text(percent)
                .foregroundStyle(.white.opacity(0.92))
                .frame(minWidth: 30, alignment: .trailing)
        }
        .font(.system(size: 10.5, weight: .medium).monospacedDigit())
        .padding(.horizontal, 6)
        .padding(.vertical, 2.5)
        .background(alignment: .leading) {
            GeometryReader { proxy in
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(tint.opacity(0.16))
                    .frame(width: max(0, proxy.size.width * fraction))
            }
        }
    }
}
