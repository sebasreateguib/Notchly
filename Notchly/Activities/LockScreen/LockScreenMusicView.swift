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
    @AppStorage(NotchSettings.motionArtworkKey) private var motionArtwork = NotchSettings.motionArtworkDefault
    @AppStorage(NotchSettings.lockScreenLyricsKey) private var lyricsEnabled = NotchSettings.lockScreenLyricsDefault
    @AppStorage(NotchSettings.lockScreenLyricsShownKey) private var lyricsShown = NotchSettings.lockScreenLyricsShownDefault
    @State private var hoveringLyrics = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Con letra, la columna se dibuja encima de la derecha de la carátula; lo demás no se mueve.
    private var showsLyrics: Bool {
        hasLyrics && lyricsShown
    }

    /// Hay letra para esta canción (el botón de mostrarla solo sale entonces).
    private var hasLyrics: Bool {
        lyricsEnabled && !music.lyrics.isEmpty && music.nowPlaying != nil
    }

    /// El video se monta solo con la pantalla a la vista y se desmonta al ocultarse, para no tener
    /// un reproductor corriendo (ni su memoria) mientras usas la Mac. Con "Reducir movimiento"
    /// queda la carátula estática.
    private var showsMotionArtwork: Bool {
        motionArtwork && !reduceMotion && !isScreenAsleep
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                background(size: geo.size)
                    // Clic en la carátula (fuera de los controles): muestra el login de macOS.
                    .contentShape(Rectangle())
                    .onTapGesture { onDismiss() }
                readabilityScrim

                lyricsLayer(size: geo.size)

                VStack(spacing: 0) {
                    clockHeader
                        .padding(.top, max(topSafeArea, 28) + 18)

                    Spacer()

                    if music.nowPlaying != nil {
                        // El mismo reproductor que al reducir la carátula, para que se vea igual.
                        // Ya está en el modo grande: tocarlo no tiene que hacer nada.
                        LockScreenMiniPlayerView(music: music, volume: volume, onExpand: {}, showsArtwork: false,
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
            .overlay(alignment: .bottomTrailing) {
                if hasLyrics {
                    lyricsButton
                        .padding(.trailing, 32)
                        .padding(.bottom, 28)
                        .transition(.opacity)
                }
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
                    // Si el álbum tiene carátula animada, el video entra encima de la estática
                    // cuando está listo (y solo con la pantalla a la vista: oculta no gasta nada).
                    ZStack {
                        Image(nsImage: artwork)
                            .interpolation(.high)
                            .resizable()
                            .aspectRatio(1, contentMode: .fit)

                        if showsMotionArtwork, let url = music.motionArtworkURL {
                            LoopingVideoView(url: url, isPlaying: true)
                                .id(url)
                                .frame(width: size.height, height: size.height)
                                .allowsHitTesting(false)
                        }
                    }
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
                // Va atada a la carátula y no a la canción: la carátula llega un momento después
                // del título (se busca la grande), y así el cambio se anima cuando de verdad cambia.
                .id(ObjectIdentifier(artwork))
                .transition(.asymmetric(
                    insertion: .modifier(active: ArtworkSwap(scale: 1.06, blur: 24, opacity: 0),
                                         identity: ArtworkSwap(scale: 1, blur: 0, opacity: 1)),
                    removal: .modifier(active: ArtworkSwap(scale: 0.98, blur: 24, opacity: 0),
                                       identity: ArtworkSwap(scale: 1, blur: 0, opacity: 1))
                ))
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .animation(.easeInOut(duration: 0.7), value: music.artwork.map(ObjectIdentifier.init))
    }

    /// La letra en una columna pegada al borde derecho, encima de la carátula (que se sigue viendo a su
    /// izquierda), sobre un degradado oscuro para que se lea con cualquier carátula. Empieza pasado el
    /// borde derecho del reproductor (centrado, ~300 pt de ancho) para no cruzarse con él.
    @ViewBuilder
    private func lyricsLayer(size: CGSize) -> some View {
        if showsLyrics, let nowPlaying = music.nowPlaying {
            ZStack(alignment: .trailing) {
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .black.opacity(0.42), location: 0.4),
                        .init(color: .black.opacity(0.74), location: 1),
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: size.width * 0.52)
                LockScreenLyricsView(lines: music.lyrics, nowPlaying: nowPlaying, isPaused: isScreenAsleep)
                    .frame(width: size.width * 0.38, height: size.height)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
            .allowsHitTesting(false)
            .transition(.opacity)
            .animation(.smooth(duration: 0.5), value: showsLyrics)
        }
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

    // MARK: - Botón de la letra

    /// Muestra u oculta la columna de letras. Mismo estilo que el botón del login, en la otra esquina.
    private var lyricsButton: some View {
        Button {
            withAnimation(.smooth(duration: 0.6)) { lyricsShown.toggle() }
        } label: {
            HStack(spacing: 8) {
                if hoveringLyrics {
                    Text(lyricsShown ? "Hide lyrics" : "Show lyrics")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.9))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay(Capsule().strokeBorder(.white.opacity(0.2), lineWidth: 0.75))
                        .transition(.opacity.combined(with: .move(edge: .trailing)))
                }

                Image(systemName: lyricsShown ? "quote.bubble.fill" : "quote.bubble")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.white.opacity(lyricsShown ? 1 : 0.8))
                    .frame(width: 40, height: 40)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(lyricsShown ? 0.5 : 0.24), lineWidth: 0.75))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(LockPressStyle())
        .onHover { hovering in
            withAnimation(.smooth(duration: 0.18)) { hoveringLyrics = hovering }
        }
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

/// Cambio de carátula: la nueva entra enfocándose y asentándose desde un poco más grande; la vieja
/// se va desenfocándose y achicándose apenas, las dos fundidas.
private struct ArtworkSwap: ViewModifier {
    let scale: CGFloat
    let blur: CGFloat
    let opacity: Double

    func body(content: Content) -> some View {
        content
            .scaleEffect(scale)
            .blur(radius: blur)
            .opacity(opacity)
    }
}

private struct LockPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.65), value: configuration.isPressed)
    }
}
