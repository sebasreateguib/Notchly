import SwiftUI

/// Alas del notch cerrado. Ocupa todo el cuerpo del notch; el centro queda vacío porque ahí está
/// el notch físico. Quién va en cada ala (README, sección 3d):
/// | Situación | Izquierda | Derecha |
/// |---|---|---|
/// | Solo música | carátula | visualizador |
/// | Agente trabajando (con o sin música) | icono del agente (con varios proveedores, sus logos se turnan) | indicador animado (con varios proveedores, un anillo con un tramo por agente) |
/// | Agentes que terminaron, sin abrir todavía | icono del último | cuántos son (verde; rojo si alguno falló) |
///
/// Con un agente trabajando y avisos sin ver, la derecha sigue igual y el aviso es un
/// puntito verde en el icono de la izquierda.
///
/// Con un agente trabajando, el agente toma las dos alas aunque suene
/// música (salvo un momento al cambiar de canción: la carátula y el visualizador toman las dos alas);
/// cuando termina, vuelven la carátula y el visualizador. Con varios agentes de un mismo
/// proveedor, cuántos son va en una bolita aparte, fuera del notch (NotchContainerView).
struct NotchPeekView: View {
    let music: MusicService
    let agents: AgentSessionStore
    /// Volumen, brillo o carga que acabas de mostrar: gana a todo lo demás mientras se ve.
    var level: NotchLevel?
    /// Agentes que terminaron con el notch cerrado: se muestran hasta que lo abras.
    var finished: [AgentFinishNotice] = []
    /// Ancho de cada ala (más anchas con el volumen, el brillo o la carga).
    var wingWidth: CGFloat = NotchGeometry.peekWingWidth
    /// Un aviso con light mode: ocupa las alas con su texto (NoticeWings).
    var showsNotice = false
    /// Cambió la canción: con un agente en las alas, la carátula ocupa un momento el ala izquierda.
    var showsTrackArtwork = false

    var body: some View {
        ZStack {
            if showsNotice, let level {
                NoticeWings(level: level, wingWidth: wingWidth)
                    .id(level.kind)
                    .transition(.blurReplace)
            } else {
                wings
                    .transition(.blurReplace)
            }
        }
        .animation(.smooth(duration: 0.2), value: showsNotice)
        .animation(.smooth(duration: 0.2), value: level?.kind)
    }

    private var wings: some View {
        let agent = agents.isActive ? agents.current : nil
        let latest = finished.last
        // Avisos de agentes sin ver, sin ninguno trabajando: alas anchas, como con el volumen.
        let showsNotices = level == nil && agent == nil && !finished.isEmpty
        let wide = level != nil || showsNotices
        let active = agent == nil ? [] : agents.activeSessions
        return HStack {
            Group {
                if let level {
                    LevelSymbol(level: level)
                } else if showsTrackArtwork, music.showsLiveActivity, agent != nil || latest != nil {
                    ArtworkView(image: music.artwork, cornerRadius: 5)
                        .frame(width: 20, height: 20)
                } else if let agent {
                    Group {
                        if agents.isMixedTeam {
                            AgentRelay(sessions: active)
                        } else {
                            AgentGlyph(agent: agent.agent, state: agent.state, size: 18)
                        }
                    }
                    .frame(width: 20, height: 20)
                    .overlay(alignment: .bottomTrailing) {
                            if !finished.isEmpty {
                                UnseenDot(failed: finished.contains(where: \.failed))
                                    .offset(x: 7, y: 6)
                                    .transition(.scale.combined(with: .opacity))
                            }
                        }
                } else if let latest {
                    AgentGlyph(agent: latest.agent, state: latest.failed ? .error : .done, size: 18)
                        .frame(width: 20, height: 20)
                        .frame(width: 32)
                        .id(latest.sessionID)
                } else if music.showsLiveActivity {
                    ArtworkView(image: music.artwork, cornerRadius: 5)
                        .frame(width: 20, height: 20)
                }
            }
            .transition(.blurReplace)
            Spacer()
            Group {
                if let level, level.kind == .charge {
                    BatteryGlyph(fraction: level.fraction)
                } else if let level, level.kind == .lowPower {
                    Text("Low\nPower")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(level.tint)
                        .lineLimit(2)
                        .fixedSize()
                        .frame(width: 44)
                } else if let level, let label = level.label {
                    // Caps Lock («On» / «Off») y copiado («Copied»): una palabra en vez de un porcentaje.
                    Text(label)
                        .font(.system(size: level.labelSize, weight: .bold, design: .rounded))
                        .foregroundStyle(level.tint)
                        .contentTransition(.interpolate)
                        .lineLimit(1)
                        .fixedSize()
                        .frame(width: 44)
                } else if let level {
                    Text(level.percent)
                        .font(.system(size: 14, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(level.tint)
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .fixedSize()
                        .frame(width: 44)
                } else if showsTrackArtwork, music.showsLiveActivity, agent != nil || latest != nil {
                    // Cambió la canción: igual que la carátula toma el ala izquierda, el visualizador toma
                    // la derecha y el loader del agente se va un momento.
                    MusicVisualizer(isPlaying: music.nowPlaying?.isPlaying == true, color: music.accentColor)
                        .frame(width: MusicVisualizer.width, height: 14)
                } else if agent != nil, agents.isMixedTeam {
                    // Con varios proveedores, el anillo toma el lugar del indicador.
                    AgentRing(sessions: active)
                } else if let agent {
                    AgentActivityIndicator(state: agent.state, color: agent.state.tint(for: agent.agent))
                } else if !finished.isEmpty {
                    UnseenNotices(count: finished.count, failed: finished.contains(where: \.failed))
                } else {
                    MusicVisualizer(isPlaying: music.nowPlaying?.isPlaying == true, color: music.accentColor)
                        .frame(width: MusicVisualizer.width, height: 14)
                }
            }
            .frame(width: wide ? 44 : 20)  // en el centro del ala
            .transition(.blurReplace)
        }
        // Centra lo de cada ala.
        .padding(.horizontal, wide ? 4 : (wingWidth - 20) / 2)
        .animation(.smooth(duration: 0.3), value: agents.isActive)
        .animation(.smooth(duration: 0.3), value: agents.isMixedTeam)
        .animation(.smooth(duration: 0.3), value: showsTrackArtwork)
        .animation(.smooth(duration: 0.3), value: finished)
        .animation(.smooth(duration: 0.3), value: active.map(\.id))
        .animation(.smooth(duration: 0.2), value: level)
    }
}

/// Agentes de varios proveedores a la vez: un relevo. Se ve un solo logo, casi al tamaño de cuando trabaja
/// uno solo; cada `period` sube y se va, y el del siguiente proveedor entra desde abajo, en el orden en que
/// llegaron. Si alguno te espera, se queda ese (si son varios, se turnan solo ellos). Cuántos son lo dice
/// el anillo de la derecha.
private struct AgentRelay: View {
    let sessions: [AgentSession]
    /// El que tiene el turno; si ya no está entre los que se turnan, se ve el primero.
    @State private var turn: AgentKind?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Segundos entre un cambio y el siguiente.
    private static let period = 1.9
    private static let change = Animation.timingCurve(0.65, 0, 0.35, 1, duration: 0.45)

    /// Los proveedores que se turnan, sin repetir.
    private var relay: [AgentKind] {
        let waiting = sessions.filter { $0.state == .waiting }
        var seen = Set<AgentKind>()
        return (waiting.isEmpty ? sessions : waiting).map(\.agent).filter { seen.insert($0).inserted }
    }

    var body: some View {
        let relay = relay
        let shown = turn.flatMap { relay.contains($0) ? $0 : nil } ?? relay.first
        ZStack {
            if let shown {
                AgentGlyph(agent: shown, state: state(of: shown), size: 17)
                    .id(shown)
                    .transition(reduceMotion ? .opacity : .asymmetric(insertion: Self.step(9), removal: Self.step(-9)))
            }
        }
        .frame(width: 20, height: 20)
        .animation(Self.change, value: shown)
        // Al cambiar quiénes se turnan, la cuenta vuelve a empezar.
        .task(id: relay) {
            turn = shown
            guard relay.count > 1 else { return }
            while true {
                try? await Task.sleep(for: .seconds(Self.period))
                guard !Task.isCancelled else { return }
                let index = turn.flatMap { relay.firstIndex(of: $0) } ?? 0
                turn = relay[(index + 1) % relay.count]
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(relay.map(\.displayName).joined(separator: ", "))
    }

    /// Con varias sesiones del mismo proveedor: la que te espera o, si no, la primera que llegó, para que
    /// el dibujo no salte de una a otra.
    private func state(of provider: AgentKind) -> AgentState {
        let own = sessions.filter { $0.agent == provider }
        return own.contains { $0.state == .waiting } ? .waiting : own.first?.state ?? .idle
    }

    private static func step(_ y: CGFloat) -> AnyTransition {
        .offset(y: y).combined(with: .scale(scale: 0.55)).combined(with: .opacity)
    }
}

/// Cuántos avisos de agentes no viste, en el ala derecha: una campana con un puntito (verde, o rojo
/// si alguno falló) y el número al lado. La campana se mueve con cada aviso nuevo.
private struct UnseenNotices: View {
    let count: Int
    let failed: Bool
    /// Sube al aparecer y con cada aviso nuevo: la campana se mueve.
    @State private var ring = 0

    var body: some View {
        HStack(spacing: 4) {
            bell
            Text(count > 99 ? "99+" : "\(count)")
                .font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(.white.opacity(0.92))
                .contentTransition(.numericText(value: Double(count)))
                .animation(.smooth(duration: 0.25), value: count)
                .lineLimit(1)
                .fixedSize()
        }
        .task {
            try? await Task.sleep(for: .milliseconds(250))
            ring += 1
        }
        .onChange(of: count) { _, _ in ring += 1 }
    }

    @ViewBuilder
    private var bell: some View {
        let image = Image(systemName: "bell.badge.fill")
            .symbolRenderingMode(.palette)
            .foregroundStyle(failed ? Color.red : Color.green, .white.opacity(0.92))
            .font(.system(size: 12, weight: .semibold))
        if #available(macOS 15, *) {
            image.symbolEffect(.wiggle.byLayer, options: .nonRepeating, value: ring)
        } else {
            image.symbolEffect(.bounce, value: ring)
        }
    }
}

/// Agentes de varios proveedores a la vez: un anillo que gira, con un tramo por cada uno en su color
/// (el del que te necesita, amarillo y latiendo) y en el centro cuántos son.
private struct AgentRing: View {
    let sessions: [AgentSession]
    /// Más tramos no se distinguen; el número sigue diciendo cuántos hay.
    private static let limit = 8
    /// Segundos por vuelta.
    private static let period = 3.0

    /// Si no entran todos, quedan seguro los que te necesitan; el orden no cambia.
    private var segments: [AgentSession] {
        guard sessions.count > Self.limit else { return sessions }
        let waiting = sessions.filter { $0.state == .waiting }
        let kept = Set((waiting + sessions.filter { $0.state != .waiting }).prefix(Self.limit).map(\.id))
        return sessions.filter { kept.contains($0.id) }
    }

    var body: some View {
        let segments = segments
        ZStack {
            TimelineView(.animation(minimumInterval: 1.0 / 60)) { context in
                let time = context.date.timeIntervalSinceReferenceDate
                let turn = time.truncatingRemainder(dividingBy: Self.period) / Self.period
                // Entre 0,35 y 1, una vez por segundo.
                let beat = 0.675 + 0.325 * cos(time * 2 * .pi)
                let spins = sessions.contains { $0.state.isWorking }
                ZStack {
                    ForEach(Array(segments.enumerated()), id: \.element.id) { index, session in
                        let part = 1 / Double(segments.count)
                        // El hueco entre tramos (las puntas redondas se comen una parte).
                        let gap = min(0.036, part * 0.22)
                        Circle()
                            .trim(from: Double(index) * part + gap, to: Double(index + 1) * part - gap)
                            .stroke(session.state.tint(for: session.agent),
                                    style: StrokeStyle(lineWidth: 2, lineCap: .round))
                            .opacity(session.state == .waiting ? beat : 1)
                    }
                }
                // Si todos te esperan, se queda quieto.
                .rotationEffect(.degrees((spins ? turn * 360 : 0) - 90))
            }
            Text("\(min(sessions.count, 99))")
                .font(.system(size: sessions.count > 9 ? 8 : 9.5, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(.white)
                .contentTransition(.numericText(value: Double(sessions.count)))
                .animation(.smooth(duration: 0.25), value: sessions.count)
        }
        .frame(width: 16, height: 16)
    }
}

/// Puntito sobre el icono del agente que trabaja: hay agentes que terminaron y no viste. Verde, o
/// rojo si alguno falló.
private struct UnseenDot: View {
    let failed: Bool

    var body: some View {
        // Una insignia con su palomita (o una X si falló): con un punto liso no se distinguía.
        ZStack {
            Circle().fill(failed ? Color.red : Color(red: 0.2, green: 0.78, blue: 0.35))
            Image(systemName: failed ? "xmark" : "checkmark")
                .font(.system(size: 6, weight: .black))
                .foregroundStyle(.white)
        }
        .frame(width: 10, height: 10)
        .padding(1.2)
        .background(Circle().fill(.black))
    }
}

/// Icono del volumen, el brillo o la carga. El rayo salta una vez al conectar el cargador.
private struct LevelSymbol: View {
    let level: NotchLevel
    @State private var bounce = 0

    var body: some View {
        Group {
            if let image = level.image {
                // Imagen copiada: su miniatura en lugar de un icono.
                ArtworkView(image: image, cornerRadius: 5)
                    .frame(width: 20, height: 20)
            } else {
                Image(systemName: level.symbol)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(level.tint)
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.bounce, value: bounce)
            }
        }
        .frame(width: 32, height: 22)
        .onAppear {
            if level.bouncesOnAppear { bounce += 1 }
        }
        .onChange(of: level.kind) { _, _ in
            if level.bouncesOnAppear { bounce += 1 }
        }
        // Caps Lock activado → desactivado (u otra copia seguida): el icono vuelve a saltar.
        .onChange(of: level.value) { _, _ in
            if level.bouncesOnAppear { bounce += 1 }
        }
    }
}

/// Símbolo de batería: se llena desde cero hasta la carga real y cambia de color según el porcentaje
/// (rojo hasta 20 %, amarillo hasta 50 %, verde después).
private struct BatteryGlyph: View {
    let fraction: Double
    /// Hasta dónde se ve llena ahora; arranca vacía y se llena al aparecer.
    @State private var drawn: Double = 0

    private static let size = CGSize(width: 26, height: 12)
    private static let inset: CGFloat = 1.8

    private var color: Color {
        switch fraction {
        case ..<0.21: Color(red: 1, green: 0.27, blue: 0.23)
        case ..<0.51: Color(red: 1, green: 0.8, blue: 0.2)
        default: Color(red: 0.3, green: 0.9, blue: 0.4)
        }
    }

    var body: some View {
        let inner = CGSize(width: Self.size.width - 2 * Self.inset, height: Self.size.height - 2 * Self.inset)
        HStack(spacing: 1.5) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                    .strokeBorder(.white.opacity(0.4), lineWidth: 1)
                // El relleno nunca baja de un piquito, para que 1 % se vea.
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(color)
                    .frame(width: max(2.5, inner.width * drawn), height: inner.height)
                    .padding(.leading, Self.inset)
                // El rayo: así se ve de un vistazo que está cargando. Blanco con contorno oscuro para
                // que se lea sobre cualquier color de relleno (y sobre la parte vacía).
                ZStack {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 9, weight: .black))
                        .foregroundStyle(.black.opacity(0.75))
                        .scaleEffect(1.32)
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 9, weight: .black))
                        .foregroundStyle(.white)
                }
                .frame(width: Self.size.width, height: Self.size.height)
                .transition(.scale(scale: 0.3).combined(with: .opacity))
            }
            .frame(width: Self.size.width, height: Self.size.height)
            // La tetilla de la batería.
            Capsule()
                .fill(.white.opacity(0.4))
                .frame(width: 1.8, height: 4.5)
        }
        .animation(.smooth(duration: 0.3), value: color)
        .onAppear { fill() }
        .onChange(of: fraction) { _, _ in fill() }
    }

    private func fill() {
        withAnimation(NotchAnimation.chargeFill.delay(0.12)) { drawn = min(1, max(0, fraction)) }
    }
}

/// Carátula con esquinas redondeadas, o un marcador si todavía no llegó.
struct ArtworkView: View {
    let image: NSImage?
    let cornerRadius: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(.white.opacity(0.1))
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    // Una imagen nueva es otra vista: así la vieja y la nueva se funden en vez de saltar.
                    .id(ObjectIdentifier(image))
                    .transition(.opacity)
            } else {
                Image(systemName: "music.note")
                    .foregroundStyle(.white.opacity(0.5))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .animation(.smooth(duration: 0.3), value: image)
    }
}
