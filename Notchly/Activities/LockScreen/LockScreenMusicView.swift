import SwiftUI

/// Reproductor de música a pantalla completa sobre la pantalla bloqueada.
/// Carátula full-bleed detrás, reloj arriba y abajo el mismo mini reproductor de cuando la reduces
/// (LockScreenMiniPlayerView), sin su carátula chica (sin robar el foco del teclado).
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

                    if music.nowPlaying != nil {
                        // El mismo reproductor que al reducir la carátula, para que se vea igual.
                        // Ya está en el modo grande: tocarlo no tiene que hacer nada.
                        LockScreenMiniPlayerView(music: music, onExpand: {}, showsArtwork: false,
                                                 seesLockScreen: false)
                            .padding(.bottom, 34)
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
                    Text(isPreview ? "Close preview" : "Show login")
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
