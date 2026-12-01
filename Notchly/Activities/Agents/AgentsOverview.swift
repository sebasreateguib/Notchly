import SwiftUI

/// La vista general del área de agentes: siempre está, haya o no agentes trabajando.
/// - Arriba, en gris: cuántas sesiones y de qué proveedores; a la derecha, lo que te queda de la ventana
///   de 5 horas, solo si hay un proveedor con límites.
/// - Con sesiones: una fila por sesión (qué le pediste, modo, proyecto y qué hace, cuánto lleva) y abajo,
///   separado por una línea, la ventana de 5 horas de cada proveedor con su barra.
/// - Sin sesiones: el límite de cada proveedor, con más espacio.
/// Tocar una fila abre el detalle de esa sesión (pasos en vivo y permisos).
struct AgentsOverview: View {
    let sessions: [AgentSession]
    let usage: ProviderUsageService
    let onSelect: (AgentSession) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            if sessions.isEmpty {
                ProviderLimitsView(usage: usage, style: .roomy)
                    .padding(.top, 4)
                Spacer(minLength: 0)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 0) {
                        ForEach(sessions) { session in
                            SessionRow(session: session) { onSelect(session) }
                        }
                    }
                }
                // Si hay más filas de las que caben, la de abajo se desvanece en vez de cortarse en seco.
                .mask(alignment: .top) {
                    VStack(spacing: 0) {
                        Rectangle()
                        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                            .frame(height: 12)
                    }
                }
                Rectangle().fill(.white.opacity(0.08)).frame(height: 1)
                ProviderLimitsView(usage: usage, style: .compact)
                    .padding(.top, 2)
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

    private var header: some View {
        HStack(spacing: 6) {
            Text(headline)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.45))
                .lineLimit(1)
            Spacer(minLength: 4)
            if usage.isLoading {
                ProgressView().controlSize(.mini).scaleEffect(0.7)
            }
            // Solo con un proveedor con límites: con varios no se sabría de cuál es, y cada uno ya
            // está en su columna abajo.
            if usage.providers.filter({ !$0.windows.isEmpty }).count == 1,
               let tightest = ProviderLimitsView.tightestPrimary(in: usage.providers) {
                Text("\(tightest.window.left)%")
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(LimitStyle.textTint(tightest.window.left))
                    .help("\(tightest.provider.agent.displayName): \(tightest.window.left)% left in the \(LimitStyle.windowName(tightest.window.label).lowercased())")
            }
        }
        .padding(.horizontal, 2)
    }

    /// «3 sessions · Claude and Codex».
    private var headline: String {
        switch sessions.count {
        case 0: "No agents working"
        case 1: "1 session · \(providerNames)"
        default: "\(sessions.count) sessions · \(providerNames)"
        }
    }

    /// Los proveedores con sesión, sin repetir: «Claude», «Claude and Codex», «Claude, Codex and Cursor».
    private var providerNames: String {
        var seen = Set<AgentKind>()
        let names = sessions.map(\.agent).filter { seen.insert($0).inserted }.map(\.displayName)
        guard names.count > 1, let last = names.last else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " and " + last
    }
}

private struct SessionRow: View {
    let session: AgentSession
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 11) {
                // Gris, como el resto de la fila; solo toma color cuando te espera o falló.
                AgentGlyph(agent: session.agent, state: session.state, size: 14)
                    .saturation(needsAttention ? 1 : 0)
                    .opacity(needsAttention ? 1 : 0.85)
                    .frame(width: 18, height: 18)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 7) {
                        Text(session.title ?? session.agent.displayName)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        if let badge = session.modeBadge {
                            Text(badge)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.75))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .background(RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(.white.opacity(0.12)))
                                .fixedSize()
                        }
                    }
                    Text("\(session.projectName) · \(session.activity)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(subtitleColor)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 8)
                elapsed
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3.5)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(.white.opacity(hovering ? 0.06 : 0)))
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }

    private var needsAttention: Bool {
        session.state == .waiting || session.state == .error
    }

    private var subtitleColor: Color {
        switch session.state {
        case .waiting: .yellow
        case .error: Color(red: 1, green: 0.45, blue: 0.4)
        default: .white.opacity(0.4)
        }
    }

    /// Tiempo de la tarea: corre mientras trabaja, queda fijo al terminar.
    @ViewBuilder
    private var elapsed: some View {
        if let start = session.taskStartedAt {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let seconds = Int((session.taskEndedAt ?? context.date).timeIntervalSince(start))
                Text(String(format: "%d:%02d", seconds / 60, seconds % 60))
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.45))
            }
        }
    }
}
