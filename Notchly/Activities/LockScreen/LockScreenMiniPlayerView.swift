import SwiftUI

/// Mini reproductor de la pantalla bloqueada: aparece cuando reduces la carátula a pantalla completa.
/// Copia el widget de "Ahora suena" de macOS que se ve en el video de referencia
/// (referencias/videos, 2026-11-27 7.25.07 PM): cristal redondeado abajo al centro, carátula
/// con el icono de la app, título, artista, progreso y controles.
/// Clic en la carátula o el título: vuelve a pantalla completa.
struct LockScreenMiniPlayerView: View {
    let music: MusicService
    /// Volumen del sistema para la barra de abajo. Quien muestre el reproductor lo arranca (`start()`).
    let volume: SystemVolumeService
    let onExpand: () -> Void
    /// `false` con la carátula a pantalla completa: ahí ya se ve la carátula, el reproductor no la repite.
    var showsArtwork = true
    /// `false` cuando va dentro de la ventana de la carátula a pantalla completa: el cristal solo
    /// tiene que ver esa ventana (ver LockScreenGlass).
    var seesLockScreen = true
    @AppStorage(NotchSettings.lockScreenGlassKey) private var glassLook = NotchSettings.lockScreenGlassDefault

    /// Tamaño del cristal: el del video (~290 × 155 pt) más la fila del volumen (24 pt).
    static let size = CGSize(width: 292, height: 180)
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
            // Dos sombras: una pegada al borde de las letras y otra difusa alrededor. Separan el texto
            // de fondos con mucho detalle sin que se note como sombra.
            .shadow(color: .black.opacity(0.45), radius: 1, y: 0.5)
            .shadow(color: .black.opacity(0.35), radius: 6)
            .background {
                ZStack {
                    glass
                    scrim
                }
            }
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
                MiniProgressRow(nowPlaying: nowPlaying) { music.seek(to: $0) }
                Spacer(minLength: 6)
                controls(nowPlaying)
                Spacer(minLength: 4)
                MiniVolumeRow(volume: volume)
            }
        }
    }

    /// Liquid Glass de verdad, que refracta y distorsiona lo que hay detrás, como el widget de macOS.
    /// Sobre la pantalla bloqueada, el cristal normal no ve el fondo y sale oscuro: LockScreenGlass lo
    /// hace tomar la imagen del servidor de ventanas. Sin tinte: la sombra del texto lo separa del fondo. El estilo se elige en Ajustes → Lock Screen.
    private var glass: some View {
        LockScreenGlass(cornerRadius: 28, look: LockScreenGlass.Look(rawValue: glassLook) ?? .liquid,
                        seesLockScreen: seesLockScreen)
    }

    /// Oscurece un poco el centro del cristal, detrás del texto y los controles, para que se lean
    /// sobre fondos con mucho detalle. Deja libres las orillas: ahí se sigue viendo
    /// la refracción del Liquid Glass.
    private var scrim: some View {
        RoundedRectangle(cornerRadius: 22, style: .continuous)
            .fill(LinearGradient(colors: [.black.opacity(0.22), .black.opacity(0.32)],
                                 startPoint: .top, endPoint: .bottom))
            .padding(7)
            .blur(radius: 8)
            .allowsHitTesting(false)
    }

    @ViewBuilder
    private func header(_ nowPlaying: NowPlaying) -> some View {
        if showsArtwork {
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
                titles(nowPlaying, alignment: .leading)
                Spacer(minLength: 4)
                visualizer(nowPlaying)
            }
        } else {
            // Sin carátula: el título y el artista al centro, y el visualizador a la derecha sin
            // empujarlos (con lugar a los dos lados para que el texto no lo pise).
            titles(nowPlaying, alignment: .center)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, MusicVisualizer.width + 8)
                .overlay(alignment: .trailing) { visualizer(nowPlaying) }
        }
    }

    private func titles(_ nowPlaying: NowPlaying, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(nowPlaying.title)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
            if let artist = nowPlaying.artist {
                Text(artist)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.8))
            }
        }
        .lineLimit(1)
    }

    private func visualizer(_ nowPlaying: NowPlaying) -> some View {
        MusicVisualizer(isPlaying: nowPlaying.isPlaying, color: music.accentColor)
            .frame(width: MusicVisualizer.width, height: 12)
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
                .foregroundStyle(.white.opacity(dimmed && !isOn ? 0.8 : 1))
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

/// Volumen del sistema: altavoz bajo, barra y altavoz alto, como el widget de macOS.
/// Se arrastra o se toca en cualquier punto de la barra. Con salidas sin control de volumen
/// (algunos monitores) queda apagada.
private struct MiniVolumeRow: View {
    let volume: SystemVolumeService

    var body: some View {
        let level = volume.isMuted ? 0 : CGFloat(volume.volume)

        HStack(spacing: 8) {
            Image(systemName: level == 0 ? "speaker.slash.fill" : "speaker.fill")
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 16)
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.28))
                    Capsule().fill(.white.opacity(0.95))
                        .frame(width: proxy.size.width * level)
                }
                .frame(height: 8)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0).onChanged { value in
                        guard proxy.size.width > 0 else { return }
                        volume.setVolume(Float(value.location.x / proxy.size.width))
                    }
                )
            }
            .frame(height: 16)
            Image(systemName: "speaker.wave.3.fill")
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 16)
        }
        .foregroundStyle(.white.opacity(0.8))
        .opacity(volume.isAvailable ? 1 : 0.35)
        .allowsHitTesting(volume.isAvailable)
    }
}

/// Progreso en una sola fila: transcurrido, barra y restante (`-m:ss`), como el widget de macOS.
/// Se toca en cualquier punto de la barra o se arrastra para hacer seek; el seek se hace al soltar,
/// y mientras arrastras la barra y los tiempos siguen al dedo.
private struct MiniProgressRow: View {
    let nowPlaying: NowPlaying
    let onSeek: (TimeInterval) -> Void

    @State private var dragFraction: Double?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let duration = nowPlaying.duration ?? 0
            let elapsed = dragFraction.map { $0 * duration } ?? nowPlaying.elapsed(at: context.date)
            let fraction = duration > 0 ? min(1, elapsed / duration) : 0

            HStack(spacing: 8) {
                Text(Self.format(elapsed))
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.28))
                        Capsule().fill(.white.opacity(0.95))
                            .frame(width: proxy.size.width * fraction)
                    }
                    .frame(height: dragFraction == nil ? 8 : 10)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard proxy.size.width > 0 else { return }
                            dragFraction = min(1, max(0, value.location.x / proxy.size.width))
                        }
                        .onEnded { _ in
                            if let dragFraction, duration > 0 { onSeek(dragFraction * duration) }
                            dragFraction = nil
                        })
                }
                .frame(height: 16)
                .animation(.smooth(duration: 0.15), value: dragFraction == nil)
                .allowsHitTesting(duration > 0)
                Text("-" + Self.format(max(0, duration - elapsed)))
            }
            .font(.system(size: 11, weight: .semibold).monospacedDigit())
            .foregroundStyle(.white.opacity(0.8))
        }
    }

    private static func format(_ seconds: TimeInterval) -> String {
        let total = Int(max(0, seconds).rounded(.down))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
