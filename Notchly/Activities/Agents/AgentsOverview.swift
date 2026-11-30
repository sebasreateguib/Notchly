import SwiftUI

/// La vista general del área de agentes: siempre está, haya o no agentes trabajando.
/// - Con sesiones: una fila por sesión (qué le pediste, modo, qué hace, cuánto lleva) y abajo lo que
///   te queda de cada proveedor.
/// - Sin sesiones: solo lo que te queda de cada proveedor, con más espacio.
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
                Spacer(minLength: 0)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 2) {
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
                Rectangle().fill(.white.opacity(0.1)).frame(height: 1)
                ProviderLimitsView(usage: usage, style: .compact)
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
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.white)
            if !sessions.isEmpty {
                Text(providerNames)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.4))
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if usage.isLoading {
                ProgressView().controlSize(.mini).scaleEffect(0.7)
            }
        }
    }

    private var headline: String {
        switch sessions.count {
        case 0: "No agents working"
        case 1: "1 session"
        default: "\(sessions.count) sessions"
        }
    }

    /// Los proveedores con sesión, sin repetir: «Claude, Codex».
    private var providerNames: String {
        var seen = Set<AgentKind>()
        return sessions.map(\.agent).filter { seen.insert($0).inserted }.map(\.displayName).joined(separator: ", ")
    }
}

private struct SessionRow: View {
    let session: AgentSession
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                AgentGlyph(agent: session.agent, state: session.state, size: 14)
                    .frame(width: 18, height: 18)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(session.title ?? session.agent.displayName)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        if let badge = session.modeBadge {
                            Text(badge)
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(session.agent.color)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(session.agent.color.opacity(0.18)))
                                .fixedSize()
                        }
                    }
                    Text("\(session.projectName) · \(session.activity)")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(subtitleColor)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 6)
                elapsed
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(.white.opacity(hovering ? 0.08 : 0)))
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }

    private var subtitleColor: Color {
        session.state == .waiting ? .yellow : .white.opacity(0.45)
    }

    /// Tiempo de la tarea: corre mientras trabaja, queda fijo al terminar.
    @ViewBuilder
    private var elapsed: some View {
        if let start = session.taskStartedAt {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let seconds = Int((session.taskEndedAt ?? context.date).timeIntervalSince(start))
                Text(String(format: "%d:%02d", seconds / 60, seconds % 60))
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.55))
            }
        }
    }
}
