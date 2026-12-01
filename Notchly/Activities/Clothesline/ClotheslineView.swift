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
    /// Entre un cable y el siguiente, cuando la pila se despliega.
    static let columnSpacing = cardWidth + 26
    /// Los cables que la pila despliega a la izquierda de la columna principal.
    static let maxExtraColumns = 3
    static let panelWidth = columnWidth + CGFloat(maxExtraColumns) * columnSpacing
    static let pileHeight = photoMaxHeight + captionHeight + 2 * inset
    /// Lo que más puede ocupar una tarjeta en la columna (para saber cuántas caben).
    static let maxSlot = pinDrop + pileHeight + gap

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

/// El tendedero, como una galería: un cable de acero que cuelga de la barra de menús junto al borde derecho de la pantalla, con
/// las capturas y las notas enmarcadas y sujetas con clips, una debajo de otra (la más nueva arriba). Entra deslizándose
/// desde el borde y vuelve a salir al irse el puntero.
///
/// En oscuro los marcos son de grafito; en claro, blancos (se elige en Ajustes → Clothesline).
///
/// Cuando el cable se llena, las más viejas se apilan en el último lugar ("+N"). Al pasar el puntero
/// por la pila, se despliegan en más hilos hacia la izquierda.
struct ClotheslineView: View {
    let store: ClotheslineStore
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let ropeX = ClotheslineLayout.ropeX(width: width)
            let ordered = Array(store.items.reversed())
            let perColumn = store.columnCapacity
            let overflow = ordered.count > perColumn
            let front = overflow ? Array(ordered.prefix(perColumn - 1)) : ordered
            let rest = overflow ? Array(ordered.dropFirst(perColumn - 1)) : []
            let extra = store.isPileExpanded ? Self.chunks(rest, size: perColumn) : []
            ZStack(alignment: .topLeading) {
                Veil(theme: GalleryTheme(colorScheme))
                    .frame(width: ClotheslineLayout.columnWidth
                        + CGFloat(extra.count) * ClotheslineLayout.columnSpacing)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .opacity(store.isRevealed ? 1 : 0)
                ClotheslineColumn(items: front, pile: rest, x: ropeX, height: geo.size.height, store: store)
                ForEach(extra.indices, id: \.self) { column in
                    ClotheslineColumn(
                        items: extra[column], pile: [],
                        x: ropeX - CGFloat(column + 1) * ClotheslineLayout.columnSpacing,
                        height: geo.size.height, store: store
                    )
                    .transition(.offset(x: 40).combined(with: .opacity))
                }
            }
            .frame(width: width, height: geo.size.height, alignment: .topLeading)
            .animation(.spring(response: 0.45, dampingFraction: 0.8), value: store.items.map(\.id))
            .animation(.spring(response: 0.4, dampingFraction: 0.82), value: store.isPileExpanded)
            .offset(x: store.isRevealed ? 0 : ClotheslineLayout.columnWidth + 10)
            .animation(store.isRevealed ? .spring(response: 0.5, dampingFraction: 0.85) : .easeIn(duration: 0.25),
                       value: store.isRevealed)
        }
    }

    private static func chunks(_ items: [ClotheslineItem], size: Int) -> [[ClotheslineItem]] {
        stride(from: 0, to: items.count, by: max(1, size)).map { Array(items[$0..<min($0 + size, items.count)]) }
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

/// Un cable con sus tarjetas y, si hace falta, la pila al final.
private struct ClotheslineColumn: View {
    let items: [ClotheslineItem]
    let pile: [ClotheslineItem]
    let x: CGFloat
    let height: CGFloat
    let store: ClotheslineStore
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let theme = GalleryTheme(colorScheme)
        let heights = items.map(ClotheslineLayout.cardHeight) + (pile.isEmpty ? [] : [ClotheslineLayout.pileHeight])
        let stack = ClotheslineLayout.stack(heights)
        let cableEnd = stack.end + 30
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

            if !pile.isEmpty {
                ClotheslinePile(items: pile, store: store)
                    .frame(width: ClotheslineLayout.cardWidth, alignment: .top)
                    .offset(x: x - ClotheslineLayout.cardWidth / 2, y: stack.tops[items.count])
                    .transition(.opacity)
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

// MARK: - Pila

/// Las tarjetas que ya no caben en el hilo, apiladas, con cuántas son. Al pasar el puntero (o con
/// un clic) se despliegan en más hilos.
private struct ClotheslinePile: View {
    /// De la más nueva a la más vieja.
    let items: [ClotheslineItem]
    let store: ClotheslineStore
    @State private var isHovering = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let theme = GalleryTheme(colorScheme)
        let shape = RoundedRectangle(cornerRadius: ClotheslineLayout.radius, style: .continuous)
        let dim = store.isPileExpanded ? 0.15 : 0.0
        VStack(spacing: ClotheslineLayout.pinDrop - ClotheslineLayout.clipHeight) {
            MetalClip()
                .zIndex(1)
            ZStack(alignment: .top) {
                // Las de atrás asoman un poco, torcidas, como un montón de fotos.
                ForEach(Array((1..<max(1, min(3, items.count))).reversed()), id: \.self) { layer in
                    PrintFrame()
                        .frame(width: ClotheslineLayout.cardWidth, height: ClotheslineLayout.pileHeight)
                        .rotationEffect(.degrees(layer % 2 == 0 ? 4 : -4.5), anchor: .top)
                        .offset(y: CGFloat(layer) * 4)
                }
                if let first = items.first {
                    FramedPrint(item: first, contentHeight: ClotheslineLayout.photoMaxHeight)
                        .overlay(shape.fill(theme.isDark ? Color.black.opacity(0.5 + dim)
                                                         : Color.white.opacity(0.65 + dim)))
                        .overlay {
                            VStack(spacing: 2) {
                                Text("+\(items.count)")
                                    .font(.system(size: 24, weight: .bold, design: .rounded))
                                Image(systemName: store.isPileExpanded ? "chevron.right" : "chevron.left")
                                    .font(.system(size: 10, weight: .bold))
                                    .opacity(0.7)
                            }
                            .foregroundStyle(theme.title)
                            // Su propia placa: lo de atrás (texto o foto) no compite con el número.
                            .padding(.horizontal, 16)
                            .padding(.vertical, 7)
                            .background(Capsule().fill(theme.frameFill[0]))
                            .overlay(Capsule().strokeBorder(theme.frameEdge, lineWidth: 0.5))
                            .shadow(color: theme.shadow.opacity(theme.shadowOpacity.mid), radius: 6, y: 3)
                        }
                }
            }
            .scaleEffect(isHovering ? 1.04 : 1, anchor: .top)
        }
        .rotationEffect(.degrees(-0.8), anchor: .top)
        .contentShape(Rectangle())
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
            store.hitRects[ClotheslineStore.pileID] = frame.insetBy(dx: -14, dy: -14)
        }
        .onHover { hovering in
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { isHovering = hovering }
            if hovering { store.isPileExpanded = true }
        }
        .onTapGesture { store.isPileExpanded.toggle() }
        .onDisappear { store.hitRects[ClotheslineStore.pileID] = nil }
    }
}

// MARK: - Tarjeta

private struct ClotheslineCard: View {
    let item: ClotheslineItem
    /// Su lugar en la columna, de arriba abajo: al entrar la columna se mecen una tras otra.
    let index: Int
    /// Hasta dónde cae al quitarla: de su lugar al borde de abajo de la ventana.
    let fallDistance: CGFloat
    let store: ClotheslineStore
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
        VStack(spacing: ClotheslineLayout.pinDrop - ClotheslineLayout.clipHeight) {
            MetalClip()
                .zIndex(1)
            FramedPrint(item: item, contentHeight: ClotheslineLayout.contentHeight(item))
                .overlay(alignment: .topTrailing) { removeButton }
                .overlay(alignment: .bottom) { copiedLabel }
                .scaleEffect(isHovering ? 1.03 : 1, anchor: .top)
                .offset(y: isHovering ? 3 : 0)
        }
        .rotationEffect(.degrees(isSwaying ? swayAmplitude : -swayAmplitude), anchor: .top)
        .keyframeAnimator(initialValue: 0.0, trigger: swingTrigger) { card, angle in
            card.rotationEffect(.degrees(angle), anchor: .top)
        } keyframes: { _ in
            swingKeyframes
        }
        // Una pieza enmarcada pesa: cuelga casi derecha.
        .rotationEffect(.degrees(item.tilt * 0.4), anchor: .top)
        .contentShape(Rectangle())
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
            store.hitRects[item.id] = frame.insetBy(dx: -14, dy: -14)
        }
        .onHover { hovering in
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { isHovering = hovering }
            if hovering { swing(strength: 0.35) }
        }
        .onTapGesture { store.copy(item) }
        .onDrag { dragProvider }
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
        .onDisappear { store.hitRects[item.id] = nil }
        // Al quitarla se suelta y cae, cada vez más rápido y girando un poco.
        .rotationEffect(.degrees(isFalling ? (item.tilt < 0 ? -12 : 12) : 0))
        .offset(y: isFalling ? fallDistance : 0)
        .opacity(isFalling ? 0 : 1)
        .animation(.timingCurve(0.5, 0, 0.9, 0.55, duration: ClotheslineStore.fallDuration), value: isFalling)
        .allowsHitTesting(!isFalling)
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
        .background(PrintFrame())
    }
}

/// Lo que muestra la tarjeta: la miniatura, la hoja de la nota o el link.
private struct CardContent: View {
    let item: ClotheslineItem
    let height: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let theme = GalleryTheme(colorScheme)
        switch item.kind {
        case .screenshot:
            if let thumbnail = item.thumbnail {
                // A sangre si cabe; si es muy alta o muy ancha, entera sobre el papel, sin recortar.
                let fills = abs((ClotheslineLayout.photoHeight(item) ?? 0) - height) < 1
                Image(nsImage: thumbnail)
                    .resizable()
                    .aspectRatio(contentMode: fills ? .fill : .fit)
                    .frame(width: ClotheslineLayout.contentWidth, height: height)
                    .background(theme.linkPaper)
            } else {
                Image(systemName: "photo")
                    .font(.system(size: 26))
                    .foregroundStyle(Paper.faintInk)
                    .frame(width: ClotheslineLayout.contentWidth, height: height)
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
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let theme = GalleryTheme(colorScheme)
        let shape = RoundedRectangle(cornerRadius: ClotheslineLayout.radius, style: .continuous)
        let opacity = theme.shadowOpacity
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
            .shadow(color: theme.shadow.opacity(opacity.near), radius: 2, y: 2)
            .shadow(color: theme.shadow.opacity(opacity.mid), radius: 7, y: 6)
            .shadow(color: theme.shadow.opacity(opacity.far), radius: 16, y: 14)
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
