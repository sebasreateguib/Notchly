import SwiftUI

/// Reproductor de música a pantalla completa sobre la pantalla bloqueada.
/// Carátula full-bleed detrás, reloj arriba y controles abajo (sin robar el foco del teclado).
struct LockScreenMusicView: View {
    let music: MusicService
    let volume: SystemVolumeService
    let topSafeArea: CGFloat
    let isScreenAsleep: Bool
    let isPreview: Bool
    let onDismiss: () -> Void

    @State private var hoveringDismiss = false

    var body: some View {
        GeometryReader { geo in
            ZStack {
                background(size: geo.size)
                    // Clic en la carátula (fuera de los controles): muestra el login de macOS.
                    .contentShape(Rectangle())
                    .onTapGesture { onDismiss() }
                readabilityScrim

                VStack(spacing: 0) {
                    clockHeader
                        .padding(.top, max(topSafeArea, 28) + 18)

                    Spacer()

                    if let nowPlaying = music.nowPlaying {
                        playerControls(nowPlaying)
                            .frame(maxWidth: 460)
                            .padding(.horizontal, 36)
                            .padding(.bottom, 58)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .overlay(alignment: .bottomLeading) {
                dismissButton
                    .padding(.leading, 32)
                    .padding(.bottom, 28)
            }
        }
        .ignoresSafeArea()
        // El fundido de entrada y salida lo hace la ventana (LockScreenWindowController):
        // la vista se crea una sola vez y queda lista para aparecer al instante.
    }

    // MARK: - Fondo

    @ViewBuilder
    private func background(size: CGSize) -> some View {
        ZStack {
            LinearGradient(
                colors: [Color(white: 0.10), Color(white: 0.04)],
                startPoint: .top,
                endPoint: .bottom
            )

            if let artwork = music.artwork {
                ZStack {
                    // Fondo: la misma carátula llenando la pantalla, muy difuminada. Como está
                    // borrosa a propósito, no importa que la imagen sea chica.
                    Image(nsImage: artwork)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: size.width, height: size.height)
                        .blur(radius: 70, opaque: true)
                        .saturation(1.15)
                        .overlay(Color.black.opacity(0.2))
                        .clipped()

                    // Carátula completa, sin recortar: cuadrada y del alto de la pantalla.
                    // Los lados se funden con el fondo para que no se vea el borde del cuadrado.
                    Image(nsImage: artwork)
                        .interpolation(.high)
                        .resizable()
                        .aspectRatio(1, contentMode: .fit)
                        .frame(height: size.height)
                        .mask {
                            LinearGradient(
                                stops: [
                                    .init(color: .clear, location: 0),
                                    .init(color: .black, location: 0.14),
                                    .init(color: .black, location: 0.86),
                                    .init(color: .clear, location: 1),
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        }
                }
                .id(music.nowPlaying?.trackID ?? "")
                .transition(.opacity)
            }
        }
        .frame(width: size.width, height: size.height)
        .animation(.easeInOut(duration: 0.45), value: music.nowPlaying?.trackID)
    }

    /// Oscurece suavemente solo arriba (reloj) y abajo (controles) para mantener el centro limpio.
    private var readabilityScrim: some View {
        VStack(spacing: 0) {
            LinearGradient(
                colors: [.black.opacity(0.36), .clear],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 180)

            Spacer()

            LinearGradient(
                colors: [.clear, .black.opacity(0.35), .black.opacity(0.68)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 360)
        }
        .allowsHitTesting(false)
    }

    // MARK: - Reloj

    @ViewBuilder
    private var clockHeader: some View {
        if isScreenAsleep {
            clockRow(for: Date())
        } else {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                clockRow(for: context.date)
            }
        }
    }

    private func clockRow(for date: Date) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text(Self.timeFormatter.string(from: date))
                .font(.system(size: 32, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(.white)
            Text(Self.dateFormatter.string(from: date))
                .font(.system(size: 32, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.88))
        }
        .shadow(color: .black.opacity(0.45), radius: 12, y: 2)
    }

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("EEEdMMM")
        return formatter
    }()

    // MARK: - Controles de música

    private func playerControls(_ nowPlaying: NowPlaying) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 3) {
                Text(nowPlaying.title)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                if let artist = nowPlaying.artist {
                    Text(artist)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(.white.opacity(0.76))
                }
            }
            .lineLimit(1)
            .shadow(color: .black.opacity(0.45), radius: 6, y: 1)
            .contentTransition(.opacity)
            .animation(.smooth(duration: 0.3), value: nowPlaying.trackID)

            LockProgressRow(
                nowPlaying: nowPlaying,
                isScreenAsleep: isScreenAsleep
            ) { music.seek(to: $0) }

            transportRow(nowPlaying)

            if volume.isAvailable {
                LockVolumeRow(volume: volume)
                    .padding(.top, 2)
            }
        }
    }

    private func transportRow(_ nowPlaying: NowPlaying) -> some View {
        HStack(spacing: 0) {
            LockModeButton(
                symbol: "shuffle",
                isOn: nowPlaying.shuffleMode?.isOn ?? false
            ) { music.toggleShuffle() }
                .disabled(!nowPlaying.supports(.setShuffleMode))

            Spacer()

            LockControlButton(symbol: "backward.fill", size: 26, weight: .semibold) {
                music.previous()
            }
            .disabled(!nowPlaying.supports(.previousTrack))

            Spacer()

            LockControlButton(
                symbol: nowPlaying.isPlaying ? "pause.fill" : "play.fill",
                size: 38,
                weight: .bold
            ) {
                music.togglePlayPause()
            }

            Spacer()

            LockControlButton(symbol: "forward.fill", size: 26, weight: .semibold) {
                music.next()
            }
            .disabled(!nowPlaying.supports(.nextTrack))

            Spacer()

            LockModeButton(
                symbol: nowPlaying.repeatMode == .track ? "repeat.1" : "repeat",
                isOn: (nowPlaying.repeatMode ?? .off) != .off
            ) { music.cycleRepeat() }
                .disabled(!nowPlaying.supports(.setRepeatMode))
        }
        .frame(height: 46)
    }

    // MARK: - Botón para revelar el login de macOS

    private var dismissButton: some View {
        Button(action: onDismiss) {
            HStack(spacing: 8) {
                Image(systemName: isPreview ? "xmark" : "laptopcomputer")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.white.opacity(0.92))
                    .frame(width: 40, height: 40)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.24), lineWidth: 0.75))

                if hoveringDismiss {
                    Text(isPreview ? "Cerrar vista previa" : "Mostrar inicio de sesión")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.9))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay(Capsule().strokeBorder(.white.opacity(0.2), lineWidth: 0.75))
                        .transition(.opacity.combined(with: .move(edge: .leading)))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(LockPressStyle())
        .onHover { hovering in
            withAnimation(.smooth(duration: 0.18)) { hoveringDismiss = hovering }
        }
    }
}

// MARK: - Subcomponentes

private struct LockPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.65), value: configuration.isPressed)
    }
}

private struct LockControlButton: View {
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
                .foregroundStyle(.white.opacity(hovering ? 1 : 0.92))
                .shadow(color: .black.opacity(0.4), radius: 8, y: 2)
                .opacity(isEnabled ? 1 : 0.35)
                .frame(width: 56, height: 46)
                .contentShape(Rectangle())
        }
        .buttonStyle(LockPressStyle())
        .onHover { hovering = $0 }
        .animation(.smooth(duration: 0.15), value: hovering)
    }
}

private struct LockModeButton: View {
    let symbol: String
    let isOn: Bool
    let action: () -> Void

    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(.white.opacity(isOn ? 1 : (hovering ? 0.9 : 0.58)))
                .overlay(alignment: .bottom) {
                    Circle()
                        .fill(.white)
                        .frame(width: 4, height: 4)
                        .offset(y: 7)
                        .opacity(isOn ? 1 : 0)
                }
                .shadow(color: .black.opacity(0.35), radius: 6, y: 1)
                .opacity(isEnabled ? 1 : 0.35)
                .frame(width: 40, height: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(LockPressStyle())
        .onHover { hovering = $0 }
        .animation(.smooth(duration: 0.18), value: isOn)
        .animation(.smooth(duration: 0.15), value: hovering)
    }
}

/// Barra de progreso con tiempo transcurrido a la izquierda y restante (`-m:ss`) a la derecha.
private struct LockProgressRow: View {
    let nowPlaying: NowPlaying
    let isScreenAsleep: Bool
    let onSeek: (TimeInterval) -> Void

    @State private var dragFraction: Double?

    var body: some View {
        if isScreenAsleep {
            content(at: Date())
        } else {
            TimelineView(.periodic(from: .now, by: 0.5)) { context in
                content(at: context.date)
            }
        }
    }

    private func content(at date: Date) -> some View {
        let duration = nowPlaying.duration ?? 0
        let elapsed = dragFraction.map { $0 * duration } ?? nowPlaying.elapsed(at: date)
        let remaining = max(0, duration - elapsed)
        let fraction = duration > 0 ? min(1, elapsed / duration) : 0

        return VStack(spacing: 7) {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.28))
                    Capsule().fill(.white)
                        .frame(width: proxy.size.width * fraction)
                }
                .frame(height: dragFraction == nil ? 6 : 8)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            dragFraction = min(1, max(0, value.location.x / proxy.size.width))
                        }
                        .onEnded { _ in
                            if let dragFraction, duration > 0 { onSeek(dragFraction * duration) }
                            dragFraction = nil
                        }
                )
            }
            .frame(height: 14)
            .animation(.smooth(duration: 0.15), value: dragFraction == nil)

            HStack {
                Text(Self.format(elapsed))
                Spacer()
                Text(duration > 0 ? "-\(Self.format(remaining))" : "0:00")
            }
            .font(.system(size: 11.5, weight: .medium).monospacedDigit())
            .foregroundStyle(.white.opacity(0.75))
            .shadow(color: .black.opacity(0.4), radius: 4, y: 1)
        }
    }

    private static func format(_ seconds: TimeInterval) -> String {
        let total = Int(max(0, seconds).rounded(.down))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// Control deslizante de volumen conectado al audio del sistema.
private struct LockVolumeRow: View {
    let volume: SystemVolumeService

    @State private var dragLevel: Float?

    var body: some View {
        let effective = dragLevel ?? (volume.isMuted ? 0 : volume.volume)

        HStack(spacing: 12) {
            Button {
                volume.setMuted(!volume.isMuted)
            } label: {
                Image(systemName: volume.isMuted || effective <= 0.001 ? "speaker.slash.fill" : "speaker.fill")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.72))
                    .frame(width: 16, height: 16)
                    .contentShape(Rectangle())
            }
            .buttonStyle(LockPressStyle())

            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.24))
                    Capsule().fill(.white.opacity(0.92))
                        .frame(width: proxy.size.width * CGFloat(effective))
                }
                .frame(height: dragLevel == nil ? 4.5 : 6.5)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let fraction = Float(min(1, max(0, value.location.x / proxy.size.width)))
                            dragLevel = fraction
                            volume.setVolume(fraction)
                        }
                        .onEnded { _ in
                            dragLevel = nil
                        }
                )
            }
            .frame(height: 14)
            .animation(.smooth(duration: 0.15), value: dragLevel == nil)

            Image(systemName: "speaker.wave.3.fill")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.72))
                .frame(width: 16, height: 16)
        }
    }
}
