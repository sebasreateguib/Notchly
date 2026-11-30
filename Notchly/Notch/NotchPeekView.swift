import SwiftUI

/// Alas del notch cerrado. Ocupa todo el cuerpo del notch; el centro queda vacío porque ahí está
/// el notch físico. Quién va en cada ala (README, sección 3d):
/// | Situación | Izquierda | Derecha |
/// |---|---|---|
/// | Solo música | carátula | visualizador |
/// | Agente trabajando (con o sin música) | icono del agente | tres puntos saltando (con varios, cuántos) |
///
/// Con un agente trabajando, el agente toma las dos alas aunque suene
/// música; cuando termina, vuelven la carátula y el visualizador.
struct NotchPeekView: View {
    let music: MusicService
    let agents: AgentSessionStore
    /// Volumen, brillo o carga que acabas de mostrar: gana a todo lo demás mientras se ve.
    var level: NotchLevel?
    /// Ancho de cada ala (más anchas con el volumen, el brillo o la carga).
    var wingWidth: CGFloat = NotchGeometry.peekWingWidth

    var body: some View {
        let agent = agents.isActive ? agents.current : nil
        HStack {
            Group {
                if let level {
                    LevelSymbol(level: level)
                } else if let agent {
                    // Quieto: lo que se mueve son los puntos de la derecha.
                    AgentGlyph(agent: agent.agent, state: agent.state, size: 18)
                        .frame(width: 20, height: 20)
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
                } else if let agent {
                    AgentActivityIndicator(state: agent.state, color: agent.state.tint(for: agent.agent),
                                           count: agents.activeCount)
                } else {
                    MusicVisualizer(isPlaying: music.nowPlaying?.isPlaying == true, color: music.accentColor)
                        .frame(width: MusicVisualizer.width, height: 14)
                }
            }
            .frame(width: level == nil ? 20 : 44)  // en el centro del ala
            .transition(.blurReplace)
        }
        // Centra lo de cada ala.
        .padding(.horizontal, level == nil ? (wingWidth - 20) / 2 : 4)
        .animation(.smooth(duration: 0.3), value: agents.isActive)
        .animation(.smooth(duration: 0.2), value: level)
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
