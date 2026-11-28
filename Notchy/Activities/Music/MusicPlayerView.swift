import SwiftUI

/// Reproductor con el notch abierto: carátula grande a la izquierda y, a la derecha,
/// título, artista, álbum, progreso y controles.
/// Tipografía, colores y botones copiados de la referencia del usuario (estilo Apple Music):
/// letra del sistema chica, botones sin fondo, play/pausa mucho más grande que el resto.
/// Todo empieza debajo del notch físico, que tapa la franja de arriba.
struct MusicPlayerView: View {
    let music: MusicService

    static let artworkSize: CGFloat = 130
    static let columnSpacing: CGFloat = 18
    static let columnWidth: CGFloat = 208

    var body: some View {
        if let nowPlaying = music.nowPlaying {
            HStack(alignment: .top, spacing: Self.columnSpacing) {
                artwork
                // La columna mide lo mismo que la carátula. Si algún día no cabe, crece hacia abajo
                // (alineada arriba) y nunca hacia arriba, donde la taparía el notch físico.
                VStack(alignment: .leading, spacing: 0) {
                    titles(nowPlaying)
                        .padding(.top, 6)
                    Spacer(minLength: 6)
                    ProgressRow(nowPlaying: nowPlaying, timeColor: music.accentColor) { music.seek(to: $0) }
                    Spacer(minLength: 4)
                    controls(nowPlaying)
                }
                .frame(width: Self.columnWidth, height: Self.artworkSize, alignment: .top)
            }
        } else {
            emptyState
        }
    }

    // MARK: - Partes

    private var artwork: some View {
        ArtworkView(image: music.artwork, cornerRadius: 12)
            .frame(width: Self.artworkSize, height: Self.artworkSize)
            // Brillo de la carátula detrás, difuminado.
            .background {
                if let image = music.artwork {
                    Image(nsImage: image)
                        .resizable()
                        .scaleEffect(1.25)
                        .blur(radius: 40)
                        .opacity(0.45)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .bottomTrailing) { sourceAppBadge }
    }

    private func titles(_ nowPlaying: NowPlaying) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(nowPlaying.title)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
            if let artist = nowPlaying.artist {
                Text(artist)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(music.accentColor)
            }
            if let album = nowPlaying.album {
                Text(album)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.55))
            }
        }
        .lineLimit(1)
        .contentTransition(.opacity)
        .animation(.smooth(duration: 0.3), value: nowPlaying.trackID)
    }

    /// Icono de la app que reproduce, en la esquina de la carátula. Clic para abrirla.
    @ViewBuilder
    private var sourceAppBadge: some View {
        if let icon = music.sourceAppIcon {
            Button { music.openSourceApp() } label: {
                Image(nsImage: icon).resizable().frame(width: 26, height: 26)
                    .shadow(color: .black.opacity(0.5), radius: 3)
            }
            .buttonStyle(.plain)
            .offset(x: 5, y: 5)
        }
    }

    /// Cinco botones repartidos parejo a lo ancho de la columna, sin fondos:
    /// los de los lados chicos, play/pausa grande y grueso.
    private func controls(_ nowPlaying: NowPlaying) -> some View {
        HStack(spacing: 0) {
            ModeButton(symbol: "shuffle", isOn: nowPlaying.shuffleMode?.isOn ?? false,
                       tint: music.accentColor) { music.toggleShuffle() }
                .disabled(!nowPlaying.supports(.setShuffleMode))
            ControlButton(symbol: "backward.fill", size: 12, weight: .semibold) { music.previous() }
                .disabled(!nowPlaying.supports(.previousTrack))
            ControlButton(symbol: nowPlaying.isPlaying ? "pause.fill" : "play.fill", size: 24, weight: .bold) {
                music.togglePlayPause()
            }
            ControlButton(symbol: "forward.fill", size: 12, weight: .semibold) { music.next() }
                .disabled(!nowPlaying.supports(.nextTrack))
            ModeButton(symbol: nowPlaying.repeatMode == .track ? "repeat.1" : "repeat",
                       isOn: (nowPlaying.repeatMode ?? .off) != .off,
                       tint: music.accentColor) { music.cycleRepeat() }
                .disabled(!nowPlaying.supports(.setRepeatMode))
        }
        .frame(height: 32)
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            Image(systemName: music.isAvailable ? "music.note" : "exclamationmark.triangle")
                .font(.system(size: 22))
            Text(music.isAvailable ? "No hay música sonando" : "Falta el adaptador de música")
                .font(.system(size: 13))
        }
        .foregroundStyle(.white.opacity(0.5))
        .frame(maxWidth: .infinity, minHeight: Self.artworkSize)
    }
}

/// Color de los botones en reposo: gris muy claro, como en la referencia. Al pasar el cursor, blanco.
private let buttonColor = Color.white.opacity(0.85)

/// Estilo común: sin fondo, se achica un poco al presionar.
private struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.86 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// Botón de reproducción. Ocupa un quinto de la fila, así los cinco quedan parejos.
private struct ControlButton: View {
    let symbol: String
    let size: CGFloat
    let weight: Font.Weight
    let action: () -> Void

    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: weight))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(hovering ? .white : buttonColor)
                .opacity(isEnabled ? 1 : 0.35)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hovering = $0 }
        .animation(.smooth(duration: 0.15), value: hovering)
    }
}

/// Botón de modo (aleatorio, repetir): apagado en gris claro como los demás,
/// encendido con el color de la carátula y un puntito debajo.
private struct ModeButton: View {
    let symbol: String
    let isOn: Bool
    let tint: Color
    let action: () -> Void

    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(isOn ? tint : (hovering ? .white : buttonColor))
                .overlay(alignment: .bottom) {
                    Circle().fill(tint)
                        .frame(width: 3, height: 3)
                        .offset(y: 6)
                        .opacity(isOn ? 1 : 0)
                }
                .opacity(isEnabled ? 1 : 0.35)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hovering = $0 }
        .animation(.smooth(duration: 0.2), value: isOn)
        .animation(.smooth(duration: 0.15), value: hovering)
    }
}

/// Barra de progreso con los tiempos debajo: transcurrido a la izquierda, duración a la derecha.
/// Se puede arrastrar para hacer seek.
private struct ProgressRow: View {
    let nowPlaying: NowPlaying
    let timeColor: Color
    let onSeek: (TimeInterval) -> Void

    @State private var dragFraction: Double?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let duration = nowPlaying.duration ?? 0
            let elapsed = dragFraction.map { $0 * duration } ?? nowPlaying.elapsed(at: context.date)
            let fraction = duration > 0 ? min(1, elapsed / duration) : 0

            VStack(spacing: 5) {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.18))
                        Capsule().fill(.white)
                            .frame(width: proxy.size.width * fraction)
                    }
                    .frame(height: dragFraction == nil ? 5 : 7)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            dragFraction = min(1, max(0, value.location.x / proxy.size.width))
                        }
                        .onEnded { _ in
                            if let dragFraction, duration > 0 { onSeek(dragFraction * duration) }
                            dragFraction = nil
                        })
                }
                .frame(height: 9)
                .animation(.smooth(duration: 0.15), value: dragFraction == nil)

                HStack {
                    Text(Self.format(elapsed))
                    Spacer()
                    Text(Self.format(duration))
                }
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(timeColor)
            }
        }
    }

    private static func format(_ seconds: TimeInterval) -> String {
        let total = Int(max(0, seconds).rounded(.down))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
