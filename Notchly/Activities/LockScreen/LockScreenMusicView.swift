import SwiftUI

/// Reproductor de música a pantalla completa sobre la pantalla bloqueada.
/// Carátula full-bleed detrás, reloj arriba y abajo el mismo mini reproductor de cuando la reduces
/// (LockScreenMiniPlayerView), sin su carátula chica (sin robar el foco del teclado).
///
/// Al reducirse (`transition.progress` de 0 a 1) la carátula o el video se encoge hasta la miniatura del
/// mini reproductor, el reproductor sube a su lugar y lo demás se desvanece. Al expandir, al revés, pero
/// más suave: la carátula se despega de la miniatura por encima del reproductor, crece con los bordes
/// difuminados y el fondo se llena antes que ella, para que no se vea un cuadrado haciendo zoom.
///
/// La carátula, estática o en video, va cuadrada y del alto de la pantalla; a los lados sigue en espejo,
/// cada vez más borrosa (ArtworkSides). Con la letra a la vista (a la derecha), ella, el reloj y el reproductor
/// se corren a la izquierda.
struct LockScreenMusicView: View {
    let music: MusicService
    let topSafeArea: CGFloat
    let isScreenAsleep: Bool
    /// Con el mini a la vista el video queda montado y en pausa: al expandir ya está listo.
    let mountsVideo: Bool
    /// Altura del cristal del mini sobre el borde de abajo de la pantalla: donde termina la animación.
    let miniBottom: CGFloat
    let transition: LockScreenTransition
    let isPreview: Bool
    /// Face ID está listo para escanear: su botón va encima del de mostrar el login. (Colgando del notch,
    /// como sin la carátula, taparía el reloj; ver FaceIDController.)
    let showsFaceID: Bool
    let onFaceID: () -> Void
    let onDismiss: () -> Void

    @AppStorage(NotchSettings.motionArtworkKey) private var motionArtwork = NotchSettings.motionArtworkDefault
    @AppStorage(NotchSettings.lockScreenLyricsKey) private var lyricsEnabled = NotchSettings.lockScreenLyricsDefault
    @AppStorage(NotchSettings.lockScreenLyricsShownKey) private var lyricsShown = NotchSettings.lockScreenLyricsShownDefault
    @State private var hoveringLyrics = false
    /// Está hecho el lugar para la letra (todo corrido a la izquierda).
    @State private var makesRoomForLyrics = false
    /// El video que ya se está viendo: debajo de él se esconde la carátula estática.
    @State private var readyVideoURL: URL?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Si hay que hacer lugar para la letra. `nil` mientras se busca la de la canción nueva: se queda como
    /// está, para no ir al centro y volver en cada cambio de canción.
    private var wantsRoomForLyrics: Bool? {
        guard lyricsEnabled, lyricsShown, music.nowPlaying != nil else { return false }
        if !music.lyrics.isEmpty { return true }
        return music.isSearchingLyrics ? nil : false
    }

    /// Hay letra para esta canción (el botón de mostrarla solo sale entonces).
    private var hasLyrics: Bool {
        lyricsEnabled && !music.lyrics.isEmpty && music.nowPlaying != nil
    }

    /// El video de la carátula animada, si toca mostrarlo. Se desmonta con la pantalla dormida o sin
    /// bloquear, para no tener un reproductor (ni su memoria) mientras usas la Mac. Con "Reducir
    /// movimiento" queda la carátula estática.
    private var videoURL: URL? {
        motionArtwork && !reduceMotion ? music.motionArtworkURL : nil
    }

    /// Separación entre el cristal del reproductor y el borde de abajo, con la carátula a pantalla completa.
    private static let playerPadding: CGFloat = 34

    var body: some View {
        MorphReader(progress: transition.progress, lyricsShift: makesRoomForLyrics ? 1 : 0) { progress, shift in
            content(progress: progress, lyricsShift: shift)
        }
        .ignoresSafeArea()
        .onChange(of: wantsRoomForLyrics, initial: true) { _, wants in
            guard let wants, wants != makesRoomForLyrics else { return }
            withAnimation(.smooth(duration: 0.6)) { makesRoomForLyrics = wants }
        }
        // Un video nuevo (o vuelto a montar) todavía no se ve.
        .onChange(of: videoURL) { readyVideoURL = nil }
        .onChange(of: mountsVideo) { readyVideoURL = nil }
        // El fundido de entrada y salida lo hace la ventana (LockScreenWindowController):
        // la vista se crea una sola vez y queda lista para aparecer al instante.
    }

    /// `progress`: 0 a pantalla completa, 1 reducida al mini. Expandir y reducir pasan por lo mismo.
    /// `lyricsShift`: 0 con todo al centro, 1 con la letra a la derecha y lo demás a la izquierda.
    private func content(progress: CGFloat, lyricsShift: CGFloat) -> some View {
        let clamped = min(1, max(0, progress))
        // El reloj, la letra y los botones se van en la primera mitad del recorrido.
        let chrome = max(0, 1 - 2 * clamped)
        let lift = miniBottom - Self.playerPadding - LockScreenMiniPlayerView.margin

        return GeometryReader { geo in
            // Lo que se corren la carátula, el reloj y el reproductor: la carátula (cuadrada, del alto
            // de la pantalla) termina pegada al borde izquierdo, y los otros centrados sobre ella.
            let shift = (geo.size.height - geo.size.width) / 2 * lyricsShift

            // Cuánto ha crecido desde la miniatura.
            let growth = 1 - clamped
            // Difuminado de los bordes: nada en la miniatura ni a pantalla completa, máximo a mitad de camino.
            let feather = 0.24 * smoothstep(growth / 0.2) * (1 - smoothstep((growth - 0.55) / 0.45))
            // El fondo está lleno desde un poco más de la mitad: la carátula nunca crece sobre el wallpaper.
            let backdrop = smoothstep(growth / 0.55)

            ZStack {
                background(size: geo.size, progress: progress, shift: shift, lyricsShift: lyricsShift,
                           backdrop: backdrop, feather: feather)
                    // Clic en la carátula (fuera de los controles): muestra el login de macOS.
                    .contentShape(Rectangle())
                    .onTapGesture { onDismiss() }
                readabilityScrim
                    .opacity(chrome)

                lyricsLayer(size: geo.size, amount: lyricsShift)
                    .opacity(chrome)

                VStack(spacing: 0) {
                    clockHeader
                        .padding(.top, max(topSafeArea, 28) + 18)
                        .opacity(chrome)
                        .offset(x: shift)

                    Spacer()

                    if music.nowPlaying != nil {
                        // El mismo reproductor que al reducir la carátula, para que se vea igual.
                        // Ya está en el modo grande: tocarlo no tiene que hacer nada.
                        LockScreenMiniPlayerView(music: music, onExpand: {}, artworkAmount: clamped,
                                                 seesLockScreen: false)
                            .padding(.bottom, Self.playerPadding)
                            // El mini siempre queda al centro: el corrimiento se deshace al reducir.
                            .offset(x: shift * (1 - progress), y: -lift * progress)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                // La carátula entre la miniatura y su tamaño grande, encima del reproductor; al crecer
                // se desvanece y queda la de atrás, que está en el mismo lugar.
                liftingArtwork(frame: artFrame(in: geo.size, progress: progress, shift: shift),
                               progress: clamped, feather: feather,
                               opacity: 1 - smoothstep(growth / 0.3))
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 12) {
                    if showsFaceID {
                        LockCornerButton(symbol: "faceid", label: "Face ID", action: onFaceID)
                            .transition(.opacity)
                    }
                    dismissButton
                }
                .animation(.easeInOut(duration: 0.25), value: showsFaceID)
                .padding(.leading, 32)
                .padding(.bottom, 28)
                .opacity(chrome)
            }
            .overlay(alignment: .bottomTrailing) {
                if hasLyrics {
                    lyricsButton
                        .padding(.trailing, 32)
                        .padding(.bottom, 28)
                        .opacity(chrome)
                        .transition(.opacity)
                }
            }
        }
    }

    // MARK: - Fondo

    /// Dónde va la carátula estática: de su lugar a pantalla completa a la miniatura.
    private func artFrame(in size: CGSize, progress: CGFloat, shift: CGFloat) -> CGRect {
        // El video va en este mismo cuadrado.
        let expanded = CGRect(x: (size.width - size.height) / 2 + shift, y: 0,
                              width: size.height, height: size.height)
        return expanded.interpolated(to: thumbnailRect(in: size), by: progress)
    }

    @ViewBuilder
    private func liftingArtwork(frame: CGRect, progress: CGFloat, feather: CGFloat, opacity: CGFloat) -> some View {
        if opacity > 0.001, let artwork = music.artwork {
            Image(nsImage: artwork)
                .interpolation(.high)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: frame.width, height: frame.height)
                .clipShape(RoundedRectangle(cornerRadius: LockScreenMiniPlayerView.artworkCornerRadius * progress,
                                            style: .continuous))
                .overlay(alignment: .bottomLeading) {
                    // El icono de la app, como en la miniatura; solo se ve muy cerca de ella.
                    if let icon = music.sourceAppIcon {
                        Image(nsImage: icon).resizable()
                            .frame(width: 18, height: 18)
                            .shadow(color: .black.opacity(0.4), radius: 2)
                            .offset(x: -3, y: 3)
                            .opacity(max(0, 1 - 10 * (1 - progress)))
                    }
                }
                .softEdges(feather)
                .position(x: frame.midX, y: frame.midY)
                .opacity(opacity)
                .allowsHitTesting(false)
        }
    }

    private func background(size: CGSize, progress: CGFloat, shift: CGFloat, lyricsShift: CGFloat,
                            backdrop: CGFloat, feather: CGFloat) -> some View {
        let clamped = min(1, max(0, progress))
        let artFrame = artFrame(in: size, progress: progress, shift: shift)
        // Al llegar a la miniatura el video deja ver la carátula estática, que es la que muestra el mini.
        let videoOpacity = min(1, (1 - clamped) / 0.35)
        let isVideoShown = mountsVideo && videoURL != nil && readyVideoURL == videoURL
        let radius = LockScreenMiniPlayerView.artworkCornerRadius * clamped
        // Los lados en espejo entran al final del crecimiento, cuando la carátula ya casi llena la pantalla.
        let sides = smoothstep((1 - clamped - 0.55) / 0.45)
        // Las orillas fundidas de la carátula se van cerrando hasta ser un cuadrado nítido.
        let edge = clamped
        // Pegada a la izquierda, ese lado ya no se funde: ahí termina la pantalla.
        let leadingEdge = min(1, max(clamped, lyricsShift))

        return ZStack {
            LinearGradient(
                colors: [Color(white: 0.10), Color(white: 0.04)],
                startPoint: .top,
                endPoint: .bottom
            )
            .opacity(backdrop)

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
                        .opacity(backdrop)

                    ArtworkSidesView(artwork: artwork, frame: artFrame)
                        .mask {
                            LinearGradient(stops: SoftEdge.stops(feather), startPoint: .top, endPoint: .bottom)
                                .frame(height: artFrame.height)
                                .position(x: size.width / 2, y: artFrame.midY)
                        }
                        .opacity(sides)

                    // Carátula completa, sin recortar: cuadrada y del alto de la pantalla.
                    // Las orillas se funden con los lados para que no se vea el borde del cuadrado.
                    Image(nsImage: artwork)
                        .interpolation(.high)
                        .resizable()
                        .aspectRatio(1, contentMode: .fit)
                        .frame(width: artFrame.width, height: artFrame.height)
                        .mask {
                            LinearGradient(
                                stops: ArtworkSides.blendStops(leading: leadingEdge, trailing: edge).map {
                                    .init(color: .black.opacity($0.alpha), location: $0.location)
                                },
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        }
                        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                        .softEdges(feather)
                        .position(x: artFrame.midX, y: artFrame.midY)
                        // Con el video encima se esconde: si no, asomaría por sus lados fundidos.
                        .opacity(isVideoShown ? 1 - videoOpacity : 1)
                        .animation(.easeInOut(duration: 0.6), value: isVideoShown)
                }
                .frame(width: size.width, height: size.height)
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

            // Si el álbum tiene carátula animada, el video ocupa el lugar de la estática, con sus mismas
            // medidas y sus propios lados en espejo, que se mueven con él. Entra encima cuando está listo.
            if mountsVideo, let url = videoURL {
                LoopingVideoView(url: url, isPlaying: !isScreenAsleep, cornerRadius: radius, feather: feather,
                                 edgeOpacity: (leadingEdge, edge), sidesOpacity: sides,
                                 onReady: { readyVideoURL = url })
                    .id(url)
                    .frame(width: artFrame.width, height: artFrame.height)
                    .position(x: artFrame.midX, y: artFrame.midY)
                    .opacity(videoOpacity)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .animation(.easeInOut(duration: 0.7), value: music.artwork.map(ObjectIdentifier.init))
        .animation(.easeInOut(duration: 0.7), value: music.motionArtworkURL)
    }

    /// Dónde dibuja la carátula el mini reproductor, en coordenadas de la pantalla.
    private func thumbnailRect(in size: CGSize) -> CGRect {
        let player = LockScreenMiniPlayerView.size
        let inset = LockScreenMiniPlayerView.inset
        let side = LockScreenMiniPlayerView.artworkSide
        return CGRect(x: (size.width - player.width) / 2 + inset,
                      y: size.height - miniBottom - player.height + inset,
                      width: side, height: side)
    }

    /// La letra en una columna pegada al borde derecho, sobre un degradado oscuro para que se lea con
    /// cualquier carátula o video. `amount` (0…1) la hace entrar desde la derecha a la par que lo demás
    /// se corre a la izquierda.
    @ViewBuilder
    private func lyricsLayer(size: CGSize, amount: CGFloat) -> some View {
        if amount > 0.001, let nowPlaying = music.nowPlaying {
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
                    .id(nowPlaying.trackID)
                    .frame(width: size.width * 0.38, height: size.height)
                    .offset(x: 48 * (1 - amount))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
            .opacity(min(1, amount))
            .allowsHitTesting(false)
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
        LockCornerButton(symbol: isPreview ? "xmark" : "laptopcomputer",
                         label: isPreview ? "Close preview" : "Show login", action: onDismiss)
    }
}

/// Un botón redondo de la esquina de abajo a la izquierda; con el puntero encima dice qué hace.
private struct LockCornerButton: View {
    let symbol: String
    let label: String
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.white.opacity(0.92))
                    .frame(width: 40, height: 40)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.24), lineWidth: 0.75))

                if isHovering {
                    Text(label)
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
        .accessibilityLabel(label)
        .onHover { hovering in
            withAnimation(.smooth(duration: 0.18)) { isHovering = hovering }
        }
    }
}

// MARK: - Animación al reducir y expandir

/// Cuánto está reducido el reproductor a pantalla completa. Lo mueve `LockScreenWindowController`.
@MainActor
@Observable
final class LockScreenTransition {
    /// 0: carátula a pantalla completa. 1: donde queda el mini reproductor.
    var progress: CGFloat = 0
}

/// Vuelve a dibujar su contenido en cada cuadro con el valor intermedio. Hace falta porque el video es
/// una vista de AppKit: solo se mueve con la animación si recibe su tamaño cuadro por cuadro.
private struct MorphReader<Content: View>: View, Animatable {
    var progress: CGFloat
    var lyricsShift: CGFloat
    let content: (CGFloat, CGFloat) -> Content

    nonisolated var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(progress, lyricsShift) }
        set { (progress, lyricsShift) = (newValue.first, newValue.second) }
    }

    var body: some View {
        content(progress, lyricsShift)
    }
}

/// De 0 a 1 arrancando y llegando despacio.
private func smoothstep(_ x: CGFloat) -> CGFloat {
    let t = min(1, max(0, x))
    return t * t * (3 - 2 * t)
}

private extension View {
    /// Funde los cuatro bordes hacia transparente. `amount` es la parte de cada lado que ocupa el fundido.
    func softEdges(_ amount: CGFloat) -> some View {
        mask {
            LinearGradient(stops: SoftEdge.stops(amount), startPoint: .leading, endPoint: .trailing)
                .mask(LinearGradient(stops: SoftEdge.stops(amount), startPoint: .top, endPoint: .bottom))
        }
    }
}

private extension CGRect {
    func interpolated(to other: CGRect, by t: CGFloat) -> CGRect {
        CGRect(x: minX + (other.minX - minX) * t,
               y: minY + (other.minY - minY) * t,
               width: max(0, width + (other.width - width) * t),
               height: max(0, height + (other.height - height) * t))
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
