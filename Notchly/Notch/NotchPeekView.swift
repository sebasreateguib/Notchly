import SwiftUI

/// Alas del notch cerrado. Ocupa todo el cuerpo del notch; el centro queda vacío porque ahí está
/// el notch físico. Quién va en cada ala (README, sección 3d):
/// | Situación | Izquierda | Derecha |
/// |---|---|---|
/// | Solo música | carátula | visualizador |
/// | Agente trabajando (con o sin música) | icono del agente | tres puntos saltando (con varios, cuántos) |
///
/// Como en el video de Droppy: con un agente trabajando, el agente toma las dos alas aunque suene
/// música; cuando termina, vuelven la carátula y el visualizador.
struct NotchPeekView: View {
    let music: MusicService
    let agents: AgentSessionStore

    var body: some View {
        let agent = agents.isActive ? agents.current : nil
        HStack {
            Group {
                if let agent {
                    // Quieto, como en Droppy: lo que se mueve son los puntos de la derecha.
                    AgentGlyph(agent: agent.agent, state: agent.state, size: 20)
                        .frame(width: 20, height: 20)
                } else if music.showsLiveActivity {
                    ArtworkView(image: music.artwork, cornerRadius: 5)
                        .frame(width: 20, height: 20)
                }
            }
            .transition(.blurReplace)
            Spacer()
            Group {
                if let agent {
                    AgentActivityIndicator(state: agent.state, color: agent.state.tint(for: agent.agent),
                                           count: agents.activeCount)
                } else {
                    MusicVisualizer(isPlaying: music.nowPlaying?.isPlaying == true, color: music.accentColor)
                        .frame(width: MusicVisualizer.width, height: 14)
                }
            }
            .frame(width: 20)  // mismo ancho que la carátula, así queda centrado en el ala
            .transition(.blurReplace)
        }
        // Centra lo de cada ala.
        .padding(.horizontal, (NotchGeometry.peekWingWidth - 20) / 2)
        .animation(.smooth(duration: 0.3), value: agents.isActive)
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
