import SwiftUI
import UniformTypeIdentifiers

// Adaptado de Tendedero (MIT), de Alejandro Buján: https://github.com/alejandrobujan/tendedero
// Copyright (c) 2026 Alejandro Buján. Licencia completa en ThirdPartyLicenses/Tendedero-MIT.txt.

enum ClotheslineLayout {
    static let cardWidth: CGFloat = 150
    static let photoMinHeight: CGFloat = 56
    static let photoMaxHeight: CGFloat = 104
    static let noteHeight: CGFloat = 84
    static let linkHeight: CGFloat = 76
    /// El marco de la pieza alrededor del contenido.
    static let inset: CGFloat = 6
    /// La ficha debajo del contenido: qué es y de cuándo.
    static let captionHeight: CGFloat = 18
    static let contentWidth = cardWidth - 2 * inset
    static let radius: CGFloat = 7
    static let clipHeight: CGFloat = 22
    /// El clip muerde la tarjeta: la tarjeta empieza 16 por debajo del clip.
    static let pinDrop: CGFloat = 16
    /// Entre una tarjeta y el clip de la siguiente.
    static let gap: CGFloat = 14
    /// Entre las tarjetas y el borde derecho de la pantalla.
    static let edgeMargin: CGFloat = 28
    /// La columna principal, con lo que se inclinan las tarjetas y su sombra: lo que entra deslizándose.
    static let columnWidth = cardWidth + edgeMargin + 40
    /// Lo que más puede ocupar una tarjeta en la columna (para saber cuántas caben).
    static let maxSlot = pinDrop + photoMaxHeight + captionHeight + 2 * inset + gap

    /// Dónde cuelga el hilo de la columna principal.
    static func ropeX(width: CGFloat) -> CGFloat { width - edgeMargin - cardWidth / 2 }

    /// Lo que mide la miniatura si ocupa todo el ancho, sin recortar.
    static func photoHeight(_ item: ClotheslineItem) -> CGFloat? {
        guard let size = item.thumbnail?.size, size.width > 0 else { return nil }
        return contentWidth * size.height / size.width
    }

    /// El alto del contenido: el de la miniatura (entre un mínimo y un máximo) o el fijo de las notas
    /// y los links.
    static func contentHeight(_ item: ClotheslineItem) -> CGFloat {
        switch item.kind {
        case .screenshot:
            guard let height = photoHeight(item) else { return 80 }
            return min(photoMaxHeight, max(photoMinHeight, height))
        case .note: return noteHeight
        case .link: return linkHeight
        }
    }

    /// Lo que mide la tarjeta, sin el clip.
    static func cardHeight(_ item: ClotheslineItem) -> CGFloat {
        contentHeight(item) + captionHeight + 2 * inset
    }

    /// Dónde empieza cada tarjeta (la parte de arriba de su pinza) y dónde termina la última.
    static func stack(_ heights: [CGFloat]) -> (tops: [CGFloat], end: CGFloat) {
        var y: CGFloat = 10
        var tops: [CGFloat] = []
        for height in heights {
            tops.append(y)
            y += pinDrop + height + gap
        }
        return (tops, y - gap)
    }

    /// Cuántas tarjetas caben en un hilo de esta altura.
    static func perColumn(height: CGFloat) -> Int {
        max(2, Int((height - 20) / maxSlot))
    }
}

/// La cuerda (estilo `.rope`), como la de Tendedero: una línea fina que cruza la pantalla de borde
/// a borde justo debajo de la barra de menús, con las piezas en fila, centradas, la más nueva a la
/// derecha. Medidas de Tendedero (`LineView.swift`, tamaño mediano).
enum RopeLayout {
    /// Donde nace la cuerda en los bordes, desde arriba de la ventana.
    static let ropeTop: CGFloat = 10
    /// Cuánto sube la pinza por encima de la cuerda.
    static let pinAbove: CGFloat = 9.5
    /// De una pieza a la siguiente.
    static let spacing = ClotheslineLayout.cardWidth + 24
    /// Hasta dónde cae una pieza que se quita.
    static let fallDistance: CGFloat = 640
    /// La franja de la cuerda: la cuerda, la pieza más alta, la sombra y lo que crece al pasar el puntero.
    /// Mientras cae una pieza, la ventana llega hasta abajo de la pantalla para que no se corte.
    static let windowHeight = ClotheslineLayout.photoMaxHeight + 120
    /// El marco de cristal.
    static let radius: CGFloat = 16
    static let inset: CGFloat = 4
    /// La pinza de aluminio mide 26 y muerde 12 del marco.
    static let clipHeight: CGFloat = 26
    static let clipBite: CGFloat = 12

    /// La cuerda cuelga como una parábola de borde a borde.
    static func sag(width: CGFloat) -> CGFloat { min(30, width * 0.018) }

    static func ropeY(x: CGFloat, width: CGFloat) -> CGFloat {
        guard width > 0 else { return ropeTop }
        let f = x / width
        return ropeTop + 4 * sag(width: width) * f * (1 - f)
    }

    /// Las piezas van `spacing` una de otra, centradas; si no caben, se juntan.
    static func x(index: Int, count: Int, width: CGFloat) -> CGFloat {
        let gaps = CGFloat(max(count - 1, 0))
        let step = gaps > 0 ? min(spacing, max(0, width - 200) / gaps) : spacing
        return width / 2 - gaps * step / 2 + CGFloat(index) * step
    }

    /// Cuántas caben sin juntarse.
    static func capacity(width: CGFloat) -> Int {
        max(1, Int((width - 200) / spacing) + 1)
    }

    /// Lo que mide el contenido dentro del marco: la captura con sus proporciones (hasta 136 × 104),
    /// o el tamaño fijo de las notas y los links.
    static func contentSize(_ item: ClotheslineItem) -> CGSize {
        let maxWidth = ClotheslineLayout.cardWidth - 14
        let maxHeight = ClotheslineLayout.photoMaxHeight
        switch item.kind {
        case .screenshot:
            guard let size = item.thumbnail?.size, size.width > 0, size.height > 0 else {
                return CGSize(width: maxWidth, height: 84)
            }
            let scale = min(maxWidth / size.width, maxHeight / size.height)
            return CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        case .note: return CGSize(width: maxWidth, height: 92)
        case .link: return CGSize(width: maxWidth, height: ClotheslineLayout.linkHeight)
        }
    }
}

/// El tendedero, como una galería: un cable de acero que cuelga de la barra de menús junto al borde derecho de la pantalla, con
/// las capturas y las notas enmarcadas y sujetas con clips, una debajo de otra (la más nueva arriba). Entra deslizándose
/// desde el borde y vuelve a salir al irse el puntero.
///
/// En oscuro los marcos son de grafito; en claro, blancos (se elige en Ajustes → Clothesline).
///
/// Solo cuelgan las 5 más nuevas (o las que quepan). Las demás esperan sin cargarse y salen una a una,
/// al final del hilo, cuando se libera un lugar.
struct ClotheslineView: View {
    let store: ClotheslineStore
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        switch store.style {
        case .wire: wire
        case .rope: RopeScene(store: store)
        }
    }

    private var wire: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let ropeX = ClotheslineLayout.ropeX(width: width)
            ZStack(alignment: .topLeading) {
                Veil(theme: GalleryTheme(colorScheme))
                    .frame(width: ClotheslineLayout.columnWidth)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .opacity(store.isRevealed ? 1 : 0)
                ClotheslineColumn(items: store.visibleItems, x: ropeX, height: geo.size.height, store: store)
            }
            .frame(width: width, height: geo.size.height, alignment: .topLeading)
            .animation(.spring(response: 0.45, dampingFraction: 0.8), value: store.visibleItems.map(\.id))
            .offset(x: store.isRevealed ? 0 : ClotheslineLayout.columnWidth + 10)
            .animation(store.isRevealed ? .spring(response: 0.5, dampingFraction: 0.85) : .easeIn(duration: 0.25),
                       value: store.isRevealed)
        }
    }
}

// MARK: - Cuerda

/// El estilo `.rope`: la cuerda de borde a borde y las piezas colgadas de ella. Al entrar baja desde
/// debajo de la barra de menús; al irse, vuelve a subir.
private struct RopeScene: View {
    let store: ClotheslineStore

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            // La más nueva, a la derecha.
            let items = Array(store.visibleItems.reversed())
            ZStack(alignment: .topLeading) {
                LineRope(width: width)
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    let x = RopeLayout.x(index: index, count: items.count, width: width)
                    let y = RopeLayout.ropeY(x: x, width: width)
                    // La ventana crece hasta abajo justo cuando empieza a caer: no se mide aquí.
                    ClotheslineCard(item: item, index: index, fallDistance: RopeLayout.fallDistance,
                                    store: store, style: .rope)
                        .frame(width: ClotheslineLayout.cardWidth, alignment: .top)
                        .offset(x: x - ClotheslineLayout.cardWidth / 2, y: y - RopeLayout.pinAbove)
                        .transition(.asymmetric(insertion: .offset(y: -46).combined(with: .opacity), removal: .opacity))
                        .zIndex(store.fallingIDs.contains(item.id) ? 1 : 0)
                }
            }
            .frame(width: width, height: geo.size.height, alignment: .topLeading)
            .animation(.spring(response: 0.5, dampingFraction: 0.78), value: items.map(\.id))
            .offset(y: store.isRevealed ? 0 : -RopeLayout.windowHeight)
            .animation(store.isRevealed ? .spring(response: 0.5, dampingFraction: 0.82) : .easeIn(duration: 0.22),
                       value: store.isRevealed)
        }
    }
}

/// Una línea fina y neutra, como la de Tendedero: el alma gris, un brillo encima y una sombra suave,
/// para que se lea sobre fondos claros y oscuros. Se desvanece en las dos puntas, como si viniera de
/// más allá de la pantalla.
private struct LineRope: View {
    let width: CGFloat

    private var path: Path {
        Path { path in
            let top = RopeLayout.ropeTop
            path.move(to: CGPoint(x: -20, y: top))
            path.addQuadCurve(to: CGPoint(x: width + 20, y: top),
                              control: CGPoint(x: width / 2, y: top + 2 * RopeLayout.sag(width: width)))
        }
    }

    var body: some View {
        ZStack {
            path.stroke(Color.black.opacity(0.22), lineWidth: 1.4).offset(y: 1.2).blur(radius: 1.2)
            path.stroke(Color(white: 0.55), lineWidth: 1.2)
            path.stroke(Color.white.opacity(0.45), lineWidth: 0.4).offset(y: -0.35)
        }
        .mask(
            LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.08),
                                   .init(color: .black, location: 0.92), .init(color: .clear, location: 1)],
                           startPoint: .leading, endPoint: .trailing)
        )
        .allowsHitTesting(false)
    }
}

// MARK: - Colores

/// Los colores de la galería en oscuro y en claro. El papel de las notas y los links es claro en
/// los dos.
private struct GalleryTheme {
    let isDark: Bool

    init(_ scheme: ColorScheme) { isDark = scheme == .dark }

    var frameFill: [Color] { isDark ? [hex(0x2A2A2E), hex(0x17171A)] : [hex(0xFFFFFF), hex(0xF5F5F7)] }
    var frameHighlight: Color { .white.opacity(isDark ? 0.16 : 1) }
    var frameEdge: Color { isDark ? .black.opacity(0.8) : hex(0x14161E, 0.18) }
    var shadow: Color { isDark ? .black : hex(0x1E202D) }
    /// De la sombra pegada al marco a la más lejana y difusa.
    var shadowOpacity: (near: Double, mid: Double, far: Double) {
        isDark ? (0.35, 0.35, 0.45) : (0.12, 0.16, 0.24)
    }
    var title: Color { isDark ? hex(0xF2F2F4) : hex(0x1B1B1E) }
    var subtitle: Color { isDark ? hex(0xB9B9C0) : hex(0x5E5F68) }

    var cable: Color { isDark ? hex(0x6F737B) : hex(0x50545C) }
    var cableStrand: Color { isDark ? hex(0xF2F3F5) : hex(0xC9CCD2) }
    var metal: [Gradient.Stop] {
        let colors = isDark
            ? [hex(0xEEF0F3), hex(0xA9ADB5), hex(0xD8DBE0), hex(0x7D818A)]
            : [hex(0xE4E6EA), hex(0x8F939C), hex(0xC4C7CE), hex(0x5F636C)]
        return zip(colors, [0, 0.45, 0.55, 1]).map { Gradient.Stop(color: $0, location: $1) }
    }

    var linkPaper: Color { isDark ? hex(0xF1EFEA) : hex(0xEFEDE7) }
    var notePaper: Color { isDark ? hex(0xFBF6E6) : hex(0xFBF2D8) }

    /// El velo que separa la columna de las ventanas de atrás.
    var veil: Color { isDark ? .black.opacity(0.6) : hex(0xDEDEE4, 0.82) }
}

private func hex(_ value: UInt32, _ opacity: Double = 1) -> Color {
    Color(.sRGB, red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255,
          blue: Double(value & 0xFF) / 255, opacity: opacity)
}

/// El degradado hacia el borde derecho de la pantalla; abajo se desvanece.
private struct Veil: View {
    let theme: GalleryTheme

    var body: some View {
        LinearGradient(colors: [theme.veil.opacity(0), theme.veil], startPoint: .leading, endPoint: .trailing)
            .mask(
                LinearGradient(stops: [.init(color: .black, location: 0.82), .init(color: .clear, location: 1)],
                               startPoint: .top, endPoint: .bottom)
            )
            .allowsHitTesting(false)
    }
}

// MARK: - Columna

/// Un cable con sus tarjetas.
private struct ClotheslineColumn: View {
    let items: [ClotheslineItem]
    let x: CGFloat
    let height: CGFloat
    let store: ClotheslineStore
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let theme = GalleryTheme(colorScheme)
        let heights = items.map(ClotheslineLayout.cardHeight)
        let stack = ClotheslineLayout.stack(heights)
        // El cable termina detrás de la última tarjeta: no sobresale por debajo.
        let cableEnd = max(0, stack.end - 6)
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                Cable(x: x, length: cableEnd)
                    .stroke(theme.cable, style: StrokeStyle(lineWidth: 2.5))
                CableStrands(x: x, length: cableEnd)
                    .stroke(theme.cableStrand, style: StrokeStyle(lineWidth: 1.1))
            }
            // Se desvanece abajo: el cable sigue colgando más allá de la última tarjeta.
            .mask(
                LinearGradient(
                    stops: [.init(color: .black, location: 0),
                            .init(color: .black, location: max(0, 1 - 40 / max(cableEnd, 1))),
                            .init(color: .clear, location: 1)],
                    startPoint: .top,
                    endPoint: UnitPoint(x: 0.5, y: cableEnd / max(height, 1))
                )
            )
            .shadow(color: theme.shadow.opacity(theme.isDark ? 0.5 : 0.25), radius: 2, x: 2.5)

            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                ClotheslineCard(item: item, index: index, fallDistance: height - stack.tops[index], store: store)
                    .frame(width: ClotheslineLayout.cardWidth, alignment: .top)
                    .offset(x: x - ClotheslineLayout.cardWidth / 2, y: stack.tops[index])
                    // Sin escala al salir: mediría desde la esquina del hilo y la correría hacia un lado.
                    .transition(.asymmetric(insertion: .offset(y: -30).combined(with: .opacity),
                                            removal: .opacity))
                    // La que cae pasa por delante de las de abajo.
                    .zIndex(store.fallingIDs.contains(item.id) ? 1 : 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// El alma del cable, desde arriba de la ventana hasta `length`. Se anima cuando cambia lo que mide.
private struct Cable: Shape {
    var x: CGFloat
    var length: CGFloat

    var animatableData: CGFloat {
        get { length }
        set { length = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: x, y: 0))
        path.addLine(to: CGPoint(x: x, y: length))
        return path
    }
}

/// Las hebras en diagonal que hacen que el cable se vea trenzado.
private struct CableStrands: Shape {
    var x: CGFloat
    var length: CGFloat

    var animatableData: CGFloat {
        get { length }
        set { length = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for y in stride(from: 0, to: length - 2, by: 4) {
            path.move(to: CGPoint(x: x - 1.25, y: y + 2))
            path.addLine(to: CGPoint(x: x + 1.25, y: y))
        }
        return path
    }
}

// MARK: - Tarjeta

/// Dónde va la pieza mientras cae (ver `ClotheslineCard.fallKeyframes`).
private struct FallPose {
    var angle: Double = 0
    var x: CGFloat = 0
    var y: CGFloat = 0
    var scale: CGFloat = 1
    var opacity: Double = 1
}

private struct ClotheslineCard: View {
    let item: ClotheslineItem
    /// Su lugar en la columna, de arriba abajo: al entrar la columna se mecen una tras otra.
    let index: Int
    /// Hasta dónde cae al quitarla: de su lugar al borde de abajo de la pantalla.
    let fallDistance: CGFloat
    let store: ClotheslineStore
    /// Cable (clip de metal, marco de grafito o blanco) o cuerda (pinza de aluminio, marco de cristal).
    var style: ClotheslineStyle = .wire
    @State private var isHovering = false
    /// Cada cambio mece la tarjeta una vez (ver `swingKeyframes`), con la fuerza de `swingStrength`.
    @State private var swingTrigger = 0
    @State private var swingStrength: Double = 1
    @State private var swingDelay: Double = 0
    /// El vaivén continuo mientras la columna está a la vista.
    @State private var isSwaying = false
    @Environment(\.colorScheme) private var colorScheme

    /// Cada tarjeta se mece a su ritmo, para que no se muevan todas a la vez.
    private var swayPeriod: Double { 2.4 + abs(item.tilt) * 0.35 }
    private var swayAmplitude: Double { 0.45 + abs(item.tilt) * 0.06 }
    private var isFalling: Bool { store.fallingIDs.contains(item.id) }

    var body: some View {
        let isRope = style == .rope
        VStack(spacing: isRope ? -RopeLayout.clipBite : ClotheslineLayout.pinDrop - ClotheslineLayout.clipHeight) {
            Group {
                if isRope { AluminiumClip() } else { MetalClip() }
            }
            // Al soltarla, la pinza se queda en la cuerda y se va apagando.
            .opacity(isFalling ? 0 : 1)
            .animation(.easeOut(duration: 0.3).delay(0.3), value: isFalling)
            .zIndex(1)
            artwork(shadows: true)
                .overlay(alignment: .topTrailing) { if !isFalling { removeButton } }
                .overlay(alignment: .bottom) { copiedLabel }
                .scaleEffect(isHovering && !isFalling ? 1.03 : 1, anchor: .top)
                .offset(y: isHovering && !isFalling ? 3 : 0)
                .keyframeAnimator(initialValue: FallPose(), trigger: isFalling) { piece, pose in
                    // Gira sobre la esquina que sigue sujeta.
                    piece
                        .rotationEffect(.degrees(pose.angle), anchor: fallSide > 0 ? .topLeading : .topTrailing)
                        .scaleEffect(pose.scale)
                        .offset(x: pose.x, y: pose.y)
                        .opacity(pose.opacity)
                } keyframes: { _ in
                    fallKeyframes
                }
        }
        .rotationEffect(.degrees(isSwaying ? swayAmplitude : -swayAmplitude), anchor: .top)
        .keyframeAnimator(initialValue: 0.0, trigger: swingTrigger) { card, angle in
            card.rotationEffect(.degrees(angle), anchor: .top)
        } keyframes: { _ in
            swingKeyframes
        }
        // Una pieza enmarcada pesa: cuelga casi derecha. En la cuerda se tuerce un poco más.
        .rotationEffect(.degrees(item.tilt * (style == .rope ? 0.8 : 0.4)), anchor: .top)
        .contentShape(Rectangle())
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
            store.hitRects[item.id] = frame.insetBy(dx: -14, dy: -14)
        }
        .onHover { hovering in
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { isHovering = hovering }
            if hovering { swing(strength: 0.35) }
        }
        .onTapGesture { store.copy(item) }
        .onDrag {
            store.draggingID = item.id
            return dragProvider
        } preview: {
            // Plana y derecha: sin sombras ni vaivén, se dibuja una sola vez y se mueve suave.
            artwork(shadows: false)
                .environment(\.colorScheme, colorScheme)
        }
        .contextMenu {
            Button("Copy") { store.copy(item) }
            Button(item.kind == .link ? "Open Link" : "Open") { store.open(item) }
            if item.kind == .screenshot {
                Button("Show in Finder") { store.showInFinder(item) }
            }
            Divider()
            Button("Remove from Line") { store.drop(item) }
        }
        .onAppear {
            // Al colgarse se mece, como si la acabaran de poner.
            swing(strength: item.tilt > 0 ? 1 : -1)
            setSwaying(store.isRevealed)
        }
        .onChange(of: store.isRevealed) { _, revealed in
            // La columna entra hacia la izquierda: la parte de abajo se queda atrás, a la derecha.
            if revealed { swing(strength: -0.9, delay: 0.08 + Double(index) * 0.06) }
            setSwaying(revealed)
        }
        .onChange(of: store.draggingID) { _, dragging in
            setSwaying(store.isRevealed && dragging == nil)
        }
        .onDisappear { store.hitRects[item.id] = nil }
        .allowsHitTesting(!isFalling)
    }

    /// Hacia dónde cae: hacia el lado al que ya estaba torcida.
    private var fallSide: Double { item.tilt < 0 ? -1 : 1 }

    /// Al quitarla: primero se suelta un lado de la pinza y la pieza gira sobre la esquina que sigue
    /// sujeta, con un pequeño rebote; después cae, cada vez más rápido, girando y yéndose un poco hacia
    /// ese lado, y se apaga al final. Dura un poco más que `fallDuration`: la pieza se descuelga antes de
    /// que termine, así nunca vuelve a su lugar.
    @KeyframesBuilder<FallPose>
    private var fallKeyframes: some Keyframes<FallPose> {
        let side = fallSide
        let drop = min(fallDistance, 640)
        // Como una caída libre (ease-in cuadrático), que llega todavía rápida abajo.
        let gravity = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.55, y: 0.085),
                                       endControlPoint: UnitPoint(x: 0.68, y: 0.53))
        KeyframeTrack(\.angle) {
            CubicKeyframe(7 * side, duration: 0.16)
            CubicKeyframe(5 * side, duration: 0.08)
            LinearKeyframe(26 * side, duration: 0.68, timingCurve: gravity)
        }
        KeyframeTrack(\.y) {
            CubicKeyframe(4, duration: 0.16)
            CubicKeyframe(3, duration: 0.08)
            LinearKeyframe(drop, duration: 0.68, timingCurve: gravity)
        }
        KeyframeTrack(\.x) {
            LinearKeyframe(0, duration: 0.24)
            LinearKeyframe(30 * side, duration: 0.68, timingCurve: .easeIn)
        }
        KeyframeTrack(\.scale) {
            LinearKeyframe(1, duration: 0.24)
            LinearKeyframe(0.94, duration: 0.68)
        }
        KeyframeTrack(\.opacity) {
            LinearKeyframe(1, duration: 0.56)
            LinearKeyframe(0, duration: 0.36, timingCurve: .easeIn)
        }
    }

    /// La pieza: enmarcada (cable) o en su marco de cristal (cuerda).
    @ViewBuilder
    private func artwork(shadows: Bool) -> some View {
        if style == .rope {
            GlassPrint(item: item, shadows: shadows)
        } else {
            FramedPrint(item: item, contentHeight: ClotheslineLayout.contentHeight(item), shadows: shadows)
        }
    }

    private func swing(strength: Double, delay: Double = 0) {
        swingStrength = strength
        swingDelay = delay
        swingTrigger += 1
    }

    /// Un balanceo que se apaga solo, de un lado al otro.
    private var swingKeyframes: some Keyframes<Double> {
        let s = swingStrength * 0.6
        return KeyframeTrack {
            // Un tramo de duración 0 da un ángulo NaN, y AppKit cierra la app.
            LinearKeyframe(0, duration: max(swingDelay, 0.01))
            CubicKeyframe(7 * s, duration: 0.18)
            CubicKeyframe(-4.5 * s, duration: 0.4)
            CubicKeyframe(2.6 * s, duration: 0.4)
            CubicKeyframe(-1.2 * s, duration: 0.4)
            CubicKeyframe(0, duration: 0.45)
        }
    }

    /// Escondida, la columna no se mueve: no gasta nada.
    private func setSwaying(_ on: Bool) {
        if on {
            withAnimation(.easeInOut(duration: swayPeriod).repeatForever(autoreverses: true)) { isSwaying = true }
        } else {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { isSwaying = false }
        }
    }

    @ViewBuilder private var removeButton: some View {
        if isHovering {
            let isDark = colorScheme == .dark
            Button { store.drop(item) } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(isDark ? Color.white : .black.opacity(0.75))
                    .frame(width: 18, height: 18)
                    .background(Circle().fill(isDark ? Color.black.opacity(0.8) : .white))
                    .overlay(Circle().strokeBorder(isDark ? Color.white.opacity(0.3) : .black.opacity(0.18),
                                                   lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
            }
            .buttonStyle(.plain)
            .offset(x: 6, y: -6)
            .transition(.scale.combined(with: .opacity))
        }
    }

    @ViewBuilder private var copiedLabel: some View {
        if store.copiedID == item.id {
            Label("Copied", systemImage: "checkmark")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(.black.opacity(0.75)))
                .offset(y: -10)
                .transition(.scale(scale: 0.8).combined(with: .opacity))
        }
    }

    private var dragProvider: NSItemProvider {
        switch item.kind {
        case .screenshot:
            return NSItemProvider(contentsOf: item.url) ?? NSItemProvider()
        case .note:
            return NSItemProvider(object: item.text as NSString)
        case .link:
            if let link = item.link { return NSItemProvider(object: link as NSURL) }
            return NSItemProvider(object: item.text as NSString)
        }
    }
}

/// La pieza completa: el marco, el contenido y su ficha.
private struct FramedPrint: View {
    let item: ClotheslineItem
    let contentHeight: CGFloat
    var shadows = true

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 3, style: .continuous)
        VStack(spacing: 0) {
            CardContent(item: item, height: contentHeight)
                .frame(width: ClotheslineLayout.contentWidth, height: contentHeight)
                .clipShape(shape)
                .overlay(shape.strokeBorder(.black.opacity(0.1), lineWidth: 0.5))
            CardCaption(item: item)
                .frame(width: ClotheslineLayout.contentWidth, height: ClotheslineLayout.captionHeight)
        }
        .padding(ClotheslineLayout.inset)
        .background(PrintFrame(shadows: shadows))
    }
}

/// Lo que muestra la tarjeta: la miniatura, la hoja de la nota o el link.
private struct CardContent: View {
    let item: ClotheslineItem
    let height: CGFloat
    var width = ClotheslineLayout.contentWidth
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let theme = GalleryTheme(colorScheme)
        switch item.kind {
        case .screenshot:
            if let thumbnail = item.thumbnail {
                // A sangre si cabe; si es muy alta o muy ancha, entera sobre el papel, sin recortar.
                let size = thumbnail.size
                let fills = size.width > 0 && abs(width * size.height / size.width - height) < 1
                Image(nsImage: thumbnail)
                    .resizable()
                    .aspectRatio(contentMode: fills ? .fill : .fit)
                    .frame(width: width, height: height)
                    .background(theme.linkPaper)
            } else {
                Image(systemName: "photo")
                    .font(.system(size: 26))
                    .foregroundStyle(Paper.faintInk)
                    .frame(width: width, height: height)
                    .background(theme.linkPaper)
            }
        case .note:
            NoteSheet(item: item)
                .background(theme.notePaper)
        case .link:
            LinkCard(link: item.link, text: item.text)
                .background(theme.linkPaper)
        }
    }
}

/// La ficha de la pieza: qué es y hace cuánto se colgó.
private struct CardCaption: View {
    let item: ClotheslineItem
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let theme = GalleryTheme(colorScheme)
        HStack(spacing: 4) {
            Text(name)
                .fontWeight(.semibold)
                .foregroundStyle(theme.title)
            Spacer(minLength: 4)
            TimelineView(.everyMinute) { context in
                Text(Self.age(of: item.date, now: context.date))
                    .monospacedDigit()
                    .foregroundStyle(theme.subtitle)
            }
        }
        .font(.system(size: 9.5, weight: .medium))
        .lineLimit(1)
        .padding(.horizontal, 2)
        .padding(.top, 3)
    }

    private var name: String {
        switch item.kind {
        case .screenshot: "Screenshot"
        case .note: item.looksLikeCode ? "Code" : "Note"
        case .link: "Link"
        }
    }

    /// "now", "5m", "3h", "2d".
    private static func age(of date: Date, now: Date) -> String {
        let minutes = Int(now.timeIntervalSince(date) / 60)
        if minutes < 1 { return "now" }
        if minutes < 60 { return "\(minutes)m" }
        if minutes < 60 * 24 { return "\(minutes / 60)h" }
        return "\(minutes / (60 * 24))d"
    }
}

/// El marco de la pieza, con sus sombras en capas.
private struct PrintFrame: View {
    var shadows = true
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let theme = GalleryTheme(colorScheme)
        let shape = RoundedRectangle(cornerRadius: ClotheslineLayout.radius, style: .continuous)
        let opacity = shadows ? theme.shadowOpacity : (near: 0, mid: 0, far: 0)
        shape
            .fill(LinearGradient(colors: theme.frameFill, startPoint: .top, endPoint: .bottom))
            .overlay(
                shape.strokeBorder(
                    LinearGradient(colors: [theme.frameHighlight, .clear], startPoint: .top, endPoint: .center),
                    lineWidth: 1
                )
            )
            .overlay(shape.inset(by: -0.25).stroke(theme.frameEdge, lineWidth: 0.5))
            .compositingGroup()
            .shadow(color: theme.shadow.opacity(opacity.near), radius: shadows ? 2 : 0, y: 2)
            .shadow(color: theme.shadow.opacity(opacity.mid), radius: shadows ? 7 : 0, y: 6)
            .shadow(color: theme.shadow.opacity(opacity.far), radius: shadows ? 16 : 0, y: 14)
    }
}

/// El clip de aluminio cepillado, con su tornillo, que sujeta la pieza al cable.
private struct MetalClip: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let theme = GalleryTheme(colorScheme)
        let shape = RoundedRectangle(cornerRadius: 3.5, style: .continuous)
        shape
            .fill(LinearGradient(stops: theme.metal, startPoint: .top, endPoint: .bottom))
            // Las vetas del cepillado.
            .overlay {
                Canvas { context, size in
                    for x in stride(from: 0.5, to: size.width, by: 1.5) {
                        context.fill(Path(CGRect(x: x, y: 0, width: 0.5, height: size.height)),
                                     with: .color(.white.opacity(0.16)))
                    }
                }
                .clipShape(shape)
            }
            .overlay(
                shape.strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.9), .black.opacity(0.2)], startPoint: .top, endPoint: .bottom),
                    lineWidth: 0.75
                )
            )
            .overlay {
                Circle()
                    .fill(AngularGradient(colors: [hex(0xF5F6F8), hex(0x62666F), hex(0xF5F6F8), hex(0x62666F), hex(0xF5F6F8)],
                                          center: .center))
                    .overlay(Circle().strokeBorder(.black.opacity(0.25), lineWidth: 0.5))
                    .frame(width: 8, height: 8)
                    .shadow(color: .black.opacity(0.45), radius: 1, y: 0.5)
            }
            .frame(width: 24, height: ClotheslineLayout.clipHeight)
            .shadow(color: theme.shadow.opacity(theme.isDark ? 0.5 : 0.35), radius: 3, y: 2.5)
    }
}

/// La pieza en la cuerda, como en Tendedero: el contenido con sus proporciones dentro de un cristal
/// nítido (el material borroso del sistema con un borde fino, iluminado desde arriba). Sin ficha.
private struct GlassPrint: View {
    let item: ClotheslineItem
    var shadows = true

    var body: some View {
        let size = RopeLayout.contentSize(item)
        let frame = RoundedRectangle(cornerRadius: RopeLayout.radius, style: .continuous)
        let inner = RoundedRectangle(cornerRadius: RopeLayout.radius - RopeLayout.inset, style: .continuous)
        CardContent(item: item, height: size.height, width: size.width)
            .frame(width: size.width, height: size.height)
            .clipShape(inner)
            .overlay(inner.strokeBorder(.white.opacity(0.18), lineWidth: 0.5))
            .padding(RopeLayout.inset)
            .background(.ultraThinMaterial, in: frame)
            .overlay(
                frame.stroke(LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.12)],
                                            startPoint: .top, endPoint: .bottom), lineWidth: 0.75)
            )
            .overlay(frame.stroke(.black.opacity(0.10), lineWidth: 0.5).padding(-0.5))
            .shadow(color: .black.opacity(shadows ? 0.18 : 0), radius: 10, y: 5)
    }
}

/// La pinza de Tendedero: una píldora de aluminio cepillado con la ranura por donde pasa la cuerda.
private struct AluminiumClip: View {
    private let metal = LinearGradient(
        stops: [.init(color: Color(white: 0.70), location: 0), .init(color: Color(white: 0.93), location: 0.35),
                .init(color: Color(white: 0.82), location: 0.65), .init(color: Color(white: 0.62), location: 1)],
        startPoint: .leading, endPoint: .trailing)

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 3.5, style: .continuous)
        shape
            .fill(metal)
            .frame(width: 9, height: RopeLayout.clipHeight)
            .overlay(
                shape.stroke(LinearGradient(colors: [.white.opacity(0.9), .black.opacity(0.18)],
                                            startPoint: .top, endPoint: .bottom), lineWidth: 0.6)
            )
            .overlay(alignment: .top) {
                Capsule()
                    .fill(.black.opacity(0.32))
                    .frame(width: 5, height: 1.4)
                    .padding(.top, 8.5)
            }
            .shadow(color: .black.opacity(0.30), radius: 2, y: 1.5)
    }
}

/// La tinta sobre el papel de las notas y los links.
private enum Paper {
    static let ink = hex(0x1B1B1E)
    static let softInk = hex(0x5C5A54)
    static let faintInk = hex(0x5C5A54, 0.6)
}

/// Una nota: el título y el resto, que se desvanece si no cabe.
private struct NoteSheet: View {
    let item: ClotheslineItem

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if item.looksLikeCode {
                Text(item.text.trimmingCharacters(in: .whitespacesAndNewlines))
                    .font(.system(size: 8.5, design: .monospaced))
                    .foregroundStyle(Paper.ink.opacity(0.85))
                    .lineSpacing(1.5)
            } else {
                Text(item.title)
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(Paper.ink)
                    .lineLimit(2)
                if !item.body.isEmpty {
                    Text(item.body)
                        .font(.system(size: 9.5))
                        .foregroundStyle(Paper.softInk)
                        .lineSpacing(1.5)
                }
            }
        }
        .padding(.horizontal, 9)
        .padding(.top, 9)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // Lo que no cabe se desvanece hacia abajo en vez de cortarse con "…".
        .mask(
            LinearGradient(stops: [.init(color: .black, location: 0.72), .init(color: .clear, location: 0.96)],
                           startPoint: .top, endPoint: .bottom)
        )
    }
}

/// Un link: el sitio arriba, en pequeño, y la página en grande. La query (casi siempre rastreo) no
/// se muestra.
private struct LinkCard: View {
    let link: URL?
    let text: String

    var body: some View {
        let page = page
        VStack(alignment: .leading, spacing: 3) {
            if page != nil {
                Text(host.uppercased())
                    .font(.system(size: 8.5, weight: .bold))
                    .tracking(1.1)
                    .foregroundStyle(Paper.softInk)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Text(page ?? host)
                .font(.system(size: 14, weight: .bold))
                .tracking(-0.2)
                .foregroundStyle(Paper.ink)
                .lineLimit(2)
                .minimumScaleFactor(0.75)
                .truncationMode(.middle)
        }
        .padding(9)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var host: String {
        guard let host = link?.host() else { return text }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// Los dos últimos tramos de la ruta, uno por línea. Nada si el link es la portada del sitio.
    private var page: String? {
        let parts = (link?.path(percentEncoded: false) ?? "").split(separator: "/").suffix(2)
        guard let last = parts.last else { return nil }
        return parts.count == 1 ? "/\(last)" : "\(parts.first ?? "")\n/\(last)"
    }
}
