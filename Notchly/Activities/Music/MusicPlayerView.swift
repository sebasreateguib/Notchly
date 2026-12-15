import SwiftUI

/// Reproductor con el notch abierto, como la referencia del usuario: arriba la carátula chica con el
/// título, el artista y el visualizador; en medio la barra con lo que va y lo que falta; abajo los
/// controles grandes, con las opciones a la izquierda y la salida de audio a la derecha.
/// Todo empieza debajo del notch físico, que tapa la franja de arriba.
struct MusicPlayerView: View {
    let music: MusicService

    /// Lo que mide el reproductor: es más compacto que las demás áreas (ver NotchGeometry.openSize).
    static let size = CGSize(width: 300, height: 124)
    /// Alto de las demás áreas del notch abierto.
    static let artworkSize: CGFloat = 130
    /// Y su ancho: la suma de estas tres (NotchGeometry.playerWidth).
    static let columnSpacing: CGFloat = 18
    static let columnWidth: CGFloat = 208

    private static let coverSize: CGFloat = 56

    /// Lo que ocupa el lugar de la barra mientras se eligen opciones o salida.
    private enum Panel: Equatable { case options, outputs }
    @State private var panel: Panel?
    @State private var outputs: [AudioOutput] = []
    @State private var currentOutput: AudioOutput?

    var body: some View {
        if let nowPlaying = music.nowPlaying {
            VStack(spacing: 0) {
                header(nowPlaying)
                Spacer(minLength: 0)
                middle(nowPlaying)
                    .frame(height: 20)
                Spacer(minLength: 0)
                controls(nowPlaying)
            }
            .frame(width: Self.size.width, height: Self.size.height)
            // La salida puede cambiar por fuera (conectar unos audífonos).
            .task {
                while !Task.isCancelled {
                    currentOutput = AudioOutputs.current()
                    try? await Task.sleep(for: .seconds(2))
                }
            }
            // Las opciones se van solas, para que la barra no quede escondida.
            .task(id: panel) {
                guard panel != nil, (try? await Task.sleep(for: .seconds(6))) != nil else { return }
                show(nil)
            }
        } else {
            emptyState
        }
    }

    // MARK: - Partes

    private func header(_ nowPlaying: NowPlaying) -> some View {
        HStack(spacing: 12) {
            // Clic en la carátula: abre la app que reproduce.
            Button { music.openSourceApp() } label: {
                ArtworkView(image: music.artwork, cornerRadius: 11)
                    .frame(width: Self.coverSize, height: Self.coverSize)
                    // Una carátula que no es cuadrada se recorta aquí.
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            }
            .buttonStyle(PressStyle())
            titles(nowPlaying)
            Spacer(minLength: 8)
            MusicVisualizer(isPlaying: nowPlaying.isPlaying, color: music.accentColor, barCount: 6)
                .frame(width: 22, height: 8)
        }
        .padding(.horizontal, 2)
    }

    private func titles(_ nowPlaying: NowPlaying) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(nowPlaying.title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
            if let artist = nowPlaying.artist {
                Text(artist)
                    .font(.system(size: 13.5))
                    .foregroundStyle(.white.opacity(0.55))
            }
        }
        .lineLimit(1)
        .contentTransition(.opacity)
        .animation(.smooth(duration: 0.3), value: nowPlaying.trackID)
    }

    @ViewBuilder
    private func middle(_ nowPlaying: NowPlaying) -> some View {
        ZStack {
            switch panel {
            case nil:
                ProgressRow(nowPlaying: nowPlaying) { music.seek(to: $0) }
                    .transition(.blurReplace)
            case .options:
                options(nowPlaying)
                    .transition(.blurReplace)
            case .outputs:
                outputPicker
                    .transition(.blurReplace)
            }
        }
    }

    private func options(_ nowPlaying: NowPlaying) -> some View {
        let repeatMode = nowPlaying.repeatMode ?? .off
        return HStack(spacing: 10) {
            Chip(symbol: "shuffle", title: "Shuffle", showsTitle: false,
                 isOn: nowPlaying.shuffleMode?.isOn ?? false,
                 tint: music.accentColor) { music.toggleShuffle() }
                .disabled(!nowPlaying.supports(.setShuffleMode))
            Chip(symbol: repeatMode == .track ? "repeat.1" : "repeat",
                 title: repeatMode == .track ? "Repeat one" : "Repeat", showsTitle: false,
                 isOn: repeatMode != .off, tint: music.accentColor) { music.cycleRepeat() }
                .disabled(!nowPlaying.supports(.setRepeatMode))
            Chip(symbol: "arrow.up.forward.app", title: "Open app", showsTitle: false, isOn: false,
                 tint: music.accentColor) { music.openSourceApp() }
        }
    }

    private var outputPicker: some View {
        HStack(spacing: 6) {
            // Caben tres: la que suena y las dos primeras de las demás.
            ForEach(outputs.prefix(3)) { output in
                Chip(symbol: output.symbol, title: output.name, isOn: output.id == currentOutput?.id,
                     tint: music.accentColor) {
                    AudioOutputs.select(output)
                    currentOutput = output
                    show(nil)
                }
            }
        }
    }

    /// Cinco columnas parejas: opciones, anterior, play/pausa, siguiente y salida.
    private func controls(_ nowPlaying: NowPlaying) -> some View {
        HStack(spacing: 0) {
            ControlButton(symbol: "ellipsis", size: 16, weight: .semibold, dimmed: panel != .options) {
                show(panel == .options ? nil : .options)
            }
            .accessibilityLabel("More actions")
            .help("More actions")
            ControlButton(symbol: "backward.fill", size: 22) { music.previous() }
                .disabled(!nowPlaying.supports(.previousTrack))
            ControlButton(symbol: nowPlaying.isPlaying ? "pause.fill" : "play.fill", size: 34) {
                music.togglePlayPause()
            }
            ControlButton(symbol: "forward.fill", size: 22) { music.next() }
                .disabled(!nowPlaying.supports(.nextTrack))
            ControlButton(symbol: currentOutput?.symbol ?? "laptopcomputer", size: 17, weight: .semibold,
                          dimmed: panel != .outputs) {
                let all = AudioOutputs.all()
                let current = AudioOutputs.current()
                currentOutput = current
                outputs = all.filter { $0.id == current?.id } + all.filter { $0.id != current?.id }
                show(panel == .outputs ? nil : .outputs)
            }
        }
        .frame(height: 36)
    }

    private func show(_ newPanel: Panel?) {
        withAnimation(.smooth(duration: 0.22)) { panel = newPanel }
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            Image(systemName: music.isAvailable ? "music.note" : "exclamationmark.triangle")
                .font(.system(size: 22))
            Text(music.isAvailable ? "Nothing playing" : "Music adapter missing")
                .font(.system(size: 13))
        }
        .foregroundStyle(.white.opacity(0.5))
        .frame(width: Self.size.width, height: Self.size.height)
    }
}

/// Color de los botones en reposo: gris muy claro, como en la referencia. Al pasar el cursor, blanco.
private let buttonColor = Color.white.opacity(0.85)
private let dimmedColor = Color.white.opacity(0.55)

/// Estilo común: sin fondo, se achica un poco al presionar.
private struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.86 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// Botón sin fondo. Ocupa un quinto de la fila, así los cinco quedan parejos. Los de las orillas van
/// más apagados.
private struct ControlButton: View {
    let symbol: String
    let size: CGFloat
    var weight: Font.Weight = .regular
    var dimmed = false
    let action: () -> Void

    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: weight))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(hovering ? .white : (dimmed ? dimmedColor : buttonColor))
                .opacity(isEnabled ? 1 : 0.35)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hovering = $0 }
        .animation(.smooth(duration: 0.15), value: hovering)
    }
}

/// Una opción (solo el icono, en un círculo) o una salida de audio (icono y nombre). La activa, con el
/// color de la carátula.
private struct Chip: View {
    let symbol: String
    /// Sin mostrarlo, queda como ayuda al dejar el cursor y para VoiceOver.
    let title: String
    var showsTitle = true
    let isOn: Bool
    let tint: Color
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: showsTitle ? 9.5 : 10, weight: .semibold))
                    .contentTransition(.symbolEffect(.replace))
                if showsTitle {
                    Text(title)
                        .font(.system(size: 10.5, weight: .semibold))
                        .lineLimit(1)
                }
            }
            .foregroundStyle(isOn ? tint : .white.opacity(0.75))
            .padding(.horizontal, showsTitle ? 9 : 0)
            // Sin nombre, el ancho es igual al alto: un círculo.
            .frame(minWidth: showsTitle ? nil : 20)
            .frame(height: 20)
            .background(.white.opacity(isOn ? 0.18 : 0.1), in: Capsule())
            .opacity(isEnabled ? 1 : 0.35)
            .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
        .help(title)
        .accessibilityLabel(title)
        .animation(.smooth(duration: 0.2), value: isOn)
    }
}

/// La barra de progreso con lo que va a la izquierda y lo que falta a la derecha.
/// Se puede arrastrar para hacer seek.
private struct ProgressRow: View {
    let nowPlaying: NowPlaying
    let onSeek: (TimeInterval) -> Void

    @State private var dragFraction: Double?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let duration = nowPlaying.duration ?? 0
            let elapsed = dragFraction.map { $0 * duration } ?? nowPlaying.elapsed(at: context.date)
            let fraction = duration > 0 ? min(1, elapsed / duration) : 0

            HStack(spacing: 10) {
                time(Self.format(elapsed), alignment: .leading)
                GeometryReader { proxy in
                    Rectangle()
                        .fill(.white.opacity(0.12))
                        .overlay(alignment: .leading) {
                            // La punta del avance es redonda, como los extremos de la barra.
                            Capsule()
                                .fill(.white.opacity(dragFraction == nil ? 0.52 : 0.85))
                                .frame(width: fraction > 0
                                       ? max(dragFraction == nil ? 10 : 13, proxy.size.width * fraction) : 0)
                        }
                        .clipShape(Capsule())
                        .frame(height: dragFraction == nil ? 10 : 13)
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
                .animation(.smooth(duration: 0.15), value: dragFraction == nil)
                time(duration > 0 ? "−" + Self.format(duration - elapsed) : "--:--", alignment: .trailing)
            }
        }
    }

    /// Ancho fijo: la barra no cambia de largo con los segundos.
    private func time(_ text: String, alignment: Alignment) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold).monospacedDigit())
            .foregroundStyle(.white.opacity(0.65))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(width: 36, alignment: alignment)
    }

    private static func format(_ seconds: TimeInterval) -> String {
        let total = Int(max(0, seconds).rounded(.down))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
