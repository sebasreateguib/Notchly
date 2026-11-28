import SwiftUI

/// Mini reproductor de la pantalla bloqueada: aparece cuando reduces la carátula a pantalla completa.
/// Copia el widget de "Ahora suena" de macOS que se ve en el video de referencia
/// (referencias/videos, 2026-11-27 7.25.07 PM): cristal redondeado abajo al centro, carátula
/// con el icono de la app, título, artista, progreso y controles.
/// Clic en la carátula o el título: vuelve a pantalla completa.
struct LockScreenMiniPlayerView: View {
    let music: MusicService
    let onExpand: () -> Void

    /// Tamaño del cristal, medido en el video (~290 × 155 pt).
    static let size = CGSize(width: 292, height: 156)
    /// Margen alrededor del cristal para que la sombra no se corte en el borde de la ventana.
    static let margin: CGFloat = 24

    private static let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)

    var body: some View {
        content
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 12)
            .frame(width: Self.size.width, height: Self.size.height)
            .environment(\.colorScheme, .dark)  // texto e iconos blancos
            // Sombra suave detrás de todo el contenido: separa el texto de fondos con mucho detalle.
            .shadow(color: .black.opacity(0.55), radius: 3, y: 1)
            .background { glass }
            .padding(Self.margin)
    }

    @ViewBuilder
    private var content: some View {
        if let nowPlaying = music.nowPlaying {
            VStack(spacing: 0) {
                header(nowPlaying)
                    .contentShape(Rectangle())
                    .onTapGesture { onExpand() }
                Spacer(minLength: 8)
                MiniProgressRow(nowPlaying: nowPlaying)
                Spacer(minLength: 6)
                controls(nowPlaying)
            }
        }
    }

    /// Cristal como el widget del video, medido cuadro a cuadro a resolución completa:
    /// - El fondo NO está difuminado: los árboles de atrás se ven nítidos.
    /// - Aclara en vez de oscurecer: un velo lechoso suave (sobre un fondo de brillo ~15 de 255,
    ///   adentro queda en ~30).
    /// - Un borde de luz fino: brillante arriba (~67 de 255 sobre ~32) y tenue en los lados.
    /// Se dibuja a mano y no con `.glassEffect`: sobre la pantalla bloqueada el cristal de macOS
    /// sale oscuro (no puede tomar lo que hay detrás).
    ///
    /// Sin difuminar, un fondo con mucho detalle y colores fuertes (letreros de neón) hace que el
    /// texto no se lea. Por eso lleva un tinte oscuro: se sigue viendo el fondo, pero apagado.
    /// (Difuminar el fondo como un cristal esmerilado necesitaría la imagen de la pantalla bloqueada,
    /// y macOS no la da: `desktopImageURL` devuelve el fondo por defecto.)
    private var glass: some View {
        ZStack {
            Self.shape.fill(.black.opacity(0.42))
            Self.shape.fill(.white.opacity(0.05))
            // Un poco más de luz arriba, como el reflejo del cristal.
            Self.shape.fill(LinearGradient(colors: [.white.opacity(0.06), .clear],
                                           startPoint: .top, endPoint: .center))
            Self.shape.strokeBorder(
                LinearGradient(stops: [
                    .init(color: .white.opacity(0.42), location: 0),
                    .init(color: .white.opacity(0.14), location: 0.35),
                    .init(color: .white.opacity(0.10), location: 0.7),
                    .init(color: .white.opacity(0.2), location: 1),
                ], startPoint: .top, endPoint: .bottom),
                lineWidth: 1
            )
        }
    }

    private func header(_ nowPlaying: NowPlaying) -> some View {
        HStack(spacing: 12) {
            ArtworkView(image: music.artwork, cornerRadius: 10)
                .frame(width: 50, height: 50)
                .overlay(alignment: .bottomLeading) {
                    if let icon = music.sourceAppIcon {
                        Image(nsImage: icon).resizable()
                            .frame(width: 18, height: 18)
                            .shadow(color: .black.opacity(0.4), radius: 2)
                            .offset(x: -3, y: 3)
                    }
                }

            VStack(alignment: .leading, spacing: 2) {
                Text(nowPlaying.title)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                if let artist = nowPlaying.artist {
                    Text(artist)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                }
            }
            .lineLimit(1)

            Spacer(minLength: 4)

            MusicVisualizer(isPlaying: nowPlaying.isPlaying, color: music.accentColor)
                .frame(width: MusicVisualizer.width, height: 12)
        }
    }

    private func controls(_ nowPlaying: NowPlaying) -> some View {
        HStack(spacing: 0) {
            MiniButton(symbol: "shuffle", size: 13, isOn: nowPlaying.shuffleMode?.isOn ?? false,
                       dimmed: true) { music.toggleShuffle() }
                .disabled(!nowPlaying.supports(.setShuffleMode))
            MiniButton(symbol: "backward.fill", size: 17) { music.previous() }
                .disabled(!nowPlaying.supports(.previousTrack))
            MiniButton(symbol: nowPlaying.isPlaying ? "pause.fill" : "play.fill", size: 24) {
                music.togglePlayPause()
            }
            MiniButton(symbol: "forward.fill", size: 17) { music.next() }
                .disabled(!nowPlaying.supports(.nextTrack))
            MiniButton(symbol: nowPlaying.repeatMode == .track ? "repeat.1" : "repeat", size: 13,
                       isOn: (nowPlaying.repeatMode ?? .off) != .off, dimmed: true) { music.cycleRepeat() }
                .disabled(!nowPlaying.supports(.setRepeatMode))
        }
        .frame(height: 30)
    }
}

/// Botón sin fondo. Los de los lados (aleatorio, repetir) van en gris y en blanco al encenderse.
private struct MiniButton: View {
    let symbol: String
    let size: CGFloat
    var isOn = false
    var dimmed = false
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(.white.opacity(dimmed && !isOn ? 0.55 : 1))
                .opacity(isEnabled ? 1 : 0.35)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(MiniPressStyle())
    }
}

private struct MiniPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.86 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.65), value: configuration.isPressed)
    }
}

/// Progreso en una sola fila: transcurrido, barra y restante (`-m:ss`), como el widget de macOS.
private struct MiniProgressRow: View {
    let nowPlaying: NowPlaying

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let duration = nowPlaying.duration ?? 0
            let elapsed = nowPlaying.elapsed(at: context.date)
            let fraction = duration > 0 ? min(1, elapsed / duration) : 0

            HStack(spacing: 8) {
                Text(Self.format(elapsed))
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.15))
                        Capsule().fill(.white.opacity(0.55))
                            .frame(width: proxy.size.width * fraction)
                    }
                    .frame(height: 8)
                    .frame(maxHeight: .infinity)
                }
                .frame(height: 12)
                Text("-" + Self.format(max(0, duration - elapsed)))
            }
            .font(.system(size: 11, weight: .medium).monospacedDigit())
            .foregroundStyle(.white.opacity(0.55))
        }
    }

    private static func format(_ seconds: TimeInterval) -> String {
        let total = Int(max(0, seconds).rounded(.down))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
