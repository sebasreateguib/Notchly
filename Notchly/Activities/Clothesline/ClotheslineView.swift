import SwiftUI
import UniformTypeIdentifiers

// Adaptado de Tendedero (MIT), de Alejandro Buján: https://github.com/alejandrobujan/tendedero
// Copyright (c) 2026 Alejandro Buján. Licencia completa en ThirdPartyLicenses/Tendedero-MIT.txt.

enum ClotheslineLayout {
    static let cardWidth: CGFloat = 150
    static let photoMaxHeight: CGFloat = 104
    static let linkHeight: CGFloat = 84
    /// El marco de cristal alrededor del contenido de la tarjeta.
    static let inset: CGFloat = 4
    static let radius: CGFloat = 16
    /// La pinza mide 24 y muerde 8 de la tarjeta: la tarjeta empieza 16 por debajo de la pinza.
    static let pinDrop: CGFloat = 16
    /// Entre una tarjeta y la pinza de la siguiente.
    static let gap: CGFloat = 18
    /// Entre las tarjetas y el borde derecho de la pantalla.
    static let edgeMargin: CGFloat = 28
    /// La columna principal, con lo que se inclinan las tarjetas y su sombra: lo que entra deslizándose.
    static let columnWidth = cardWidth + edgeMargin + 40
    /// Entre un hilo y el siguiente, cuando la pila se despliega.
    static let columnSpacing = cardWidth + 26
    /// Los hilos que la pila despliega a la izquierda de la columna principal.
    static let maxExtraColumns = 3
    static let panelWidth = columnWidth + CGFloat(maxExtraColumns) * columnSpacing
    static let pileHeight = photoMaxHeight + 2 * inset
    /// Lo que más puede ocupar una tarjeta en la columna (para saber cuántas caben).
    static let maxSlot = pinDrop + photoMaxHeight + 2 * inset + gap

    /// Dónde cuelga el hilo de la columna principal.
    static func ropeX(width: CGFloat) -> CGFloat { width - edgeMargin - cardWidth / 2 }

    /// Lo que mide la tarjeta (sin la pinza): la miniatura tal como entra en la tarjeta, o el tamaño
    /// fijo de las notas y los links.
    static func cardHeight(_ item: ClotheslineItem) -> CGFloat {
        let content: CGFloat
        switch item.kind {
        case .screenshot:
            if let size = item.thumbnail?.size, size.width > 0 {
                content = min(photoMaxHeight, (cardWidth - 2 * inset) * size.height / size.width)
            } else {
                content = 80
            }
        case .note: content = photoMaxHeight
        case .link: content = linkHeight
        }
        return content + 2 * inset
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

/// El tendedero: un hilo que cuelga de la barra de menús junto al borde derecho de la pantalla, con
/// las capturas y las notas prendidas una debajo de otra (la más nueva arriba). Entra deslizándose
/// desde el borde y vuelve a salir al irse el puntero.
///
/// Cuando el hilo se llena, las más viejas se apilan en el último lugar ("+N"). Al pasar el puntero
/// por la pila, se despliegan en más hilos hacia la izquierda.
struct ClotheslineView: View {
    let store: ClotheslineStore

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
        .environment(\.colorScheme, .dark)
    }

    private static func chunks(_ items: [ClotheslineItem], size: Int) -> [[ClotheslineItem]] {
        stride(from: 0, to: items.count, by: max(1, size)).map { Array(items[$0..<min($0 + size, items.count)]) }
    }
}

/// Un hilo con sus tarjetas y, si hace falta, la pila al final.
private struct ClotheslineColumn: View {
    let items: [ClotheslineItem]
    let pile: [ClotheslineItem]
    let x: CGFloat
    let height: CGFloat
    let store: ClotheslineStore

    var body: some View {
        let heights = items.map(ClotheslineLayout.cardHeight) + (pile.isEmpty ? [] : [ClotheslineLayout.pileHeight])
        let stack = ClotheslineLayout.stack(heights)
        let ropeEnd = stack.end + 30
        ZStack(alignment: .topLeading) {
            Rope(x: x, length: ropeEnd)
                .stroke(
                    // Se desvanece abajo: el hilo sigue colgando más allá de la última tarjeta.
                    LinearGradient(
                        stops: [.init(color: .white.opacity(0.5), location: 0),
                                .init(color: .white.opacity(0.5), location: max(0, 1 - 40 / max(ropeEnd, 1))),
                                .init(color: .white.opacity(0), location: 1)],
                        startPoint: .top,
                        endPoint: UnitPoint(x: 0.5, y: ropeEnd / max(height, 1))
                    ),
                    style: StrokeStyle(lineWidth: 1.5, lineCap: .round)
                )
                .shadow(color: .black.opacity(0.35), radius: 1.5, x: 1)

            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                ClotheslineCard(item: item, index: index, store: store)
                    .frame(width: ClotheslineLayout.cardWidth, alignment: .top)
                    .offset(x: x - ClotheslineLayout.cardWidth / 2, y: stack.tops[index])
                    .transition(.asymmetric(
                        insertion: .offset(y: -30).combined(with: .opacity),
                        removal: .scale(scale: 0.85, anchor: .top).combined(with: .opacity)
                    ))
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

/// El hilo, desde arriba de la ventana hasta `length`. Se anima cuando cambia lo que mide.
private struct Rope: Shape {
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

// MARK: - Pila

/// Las tarjetas que ya no caben en el hilo, apiladas, con cuántas son. Al pasar el puntero (o con
/// un clic) se despliegan en más hilos.
private struct ClotheslinePile: View {
    /// De la más nueva a la más vieja.
    let items: [ClotheslineItem]
    let store: ClotheslineStore
    @State private var isHovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: ClotheslineLayout.radius, style: .continuous)
        VStack(spacing: -8) {
            Clothespin()
                .zIndex(1)
            ZStack(alignment: .top) {
                // Las de atrás asoman un poco, torcidas, como un montón de fotos.
                ForEach(Array((1..<max(1, min(3, items.count))).reversed()), id: \.self) { layer in
                    CardGlass()
                        .frame(width: ClotheslineLayout.cardWidth, height: ClotheslineLayout.pileHeight)
                        .rotationEffect(.degrees(layer % 2 == 0 ? 4 : -4.5), anchor: .top)
                        .offset(y: CGFloat(layer) * 4)
                }
                if let first = items.first {
                    CardContent(item: first)
                        .padding(ClotheslineLayout.inset)
                        .frame(width: ClotheslineLayout.cardWidth, height: ClotheslineLayout.pileHeight)
                        .background(CardGlass())
                        .overlay(shape.fill(.black.opacity(store.isPileExpanded ? 0.55 : 0.4)))
                        .overlay {
                            VStack(spacing: 2) {
                                Text("+\(items.count)")
                                    .font(.system(size: 24, weight: .bold, design: .rounded))
                                Image(systemName: store.isPileExpanded ? "chevron.right" : "chevron.left")
                                    .font(.system(size: 10, weight: .bold))
                                    .opacity(0.7)
                            }
                            .foregroundStyle(.white)
                        }
                }
            }
            .shadow(color: .black.opacity(0.35), radius: 10, y: 6)
            .scaleEffect(isHovering ? 1.04 : 1, anchor: .top)
        }
        .rotationEffect(.degrees(-1.5), anchor: .top)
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
    let store: ClotheslineStore
    @State private var isHovering = false
    /// Cada cambio mece la tarjeta una vez (ver `swingKeyframes`), con la fuerza de `swingStrength`.
    @State private var swingTrigger = 0
    @State private var swingStrength: Double = 1
    @State private var swingDelay: Double = 0
    /// El vaivén continuo mientras la columna está a la vista.
    @State private var isSwaying = false

    /// Cada tarjeta se mece a su ritmo, para que no se muevan todas a la vez.
    private var swayPeriod: Double { 2.4 + abs(item.tilt) * 0.35 }
    private var swayAmplitude: Double { 0.9 + abs(item.tilt) * 0.12 }

    var body: some View {
        VStack(spacing: -8) {
            Clothespin()
                .zIndex(1)
            CardContent(item: item)
                .padding(ClotheslineLayout.inset)
                .background(CardGlass())
                .overlay(alignment: .topTrailing) { removeButton }
                .overlay(alignment: .bottom) { copiedLabel }
                .shadow(color: .black.opacity(0.35), radius: 10, y: 6)
                .scaleEffect(isHovering ? 1.04 : 1, anchor: .top)
        }
        .rotationEffect(.degrees(isSwaying ? swayAmplitude : -swayAmplitude), anchor: .top)
        .keyframeAnimator(initialValue: 0.0, trigger: swingTrigger) { card, angle in
            card.rotationEffect(.degrees(angle), anchor: .top)
        } keyframes: { _ in
            swingKeyframes
        }
        .rotationEffect(.degrees(item.tilt), anchor: .top)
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
            Button("Remove from Line") { store.remove(item) }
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
    }

    private func swing(strength: Double, delay: Double = 0) {
        swingStrength = strength
        swingDelay = delay
        swingTrigger += 1
    }

    /// Un balanceo que se apaga solo, de un lado al otro.
    private var swingKeyframes: some Keyframes<Double> {
        let s = swingStrength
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
            Button { store.remove(item) } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 18, height: 18)
                    .background(Circle().fill(.black.opacity(0.75)))
                    .overlay(Circle().strokeBorder(.white.opacity(0.3), lineWidth: 0.5))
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

/// Lo que muestra la tarjeta: la miniatura, la hoja de la nota o el link.
private struct CardContent: View {
    let item: ClotheslineItem

    var body: some View {
        let width = ClotheslineLayout.cardWidth - 2 * ClotheslineLayout.inset
        let shape = RoundedRectangle(cornerRadius: ClotheslineLayout.radius - ClotheslineLayout.inset, style: .continuous)
        switch item.kind {
        case .screenshot:
            if let thumbnail = item.thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: width, maxHeight: ClotheslineLayout.photoMaxHeight)
                    .clipShape(shape)
            } else {
                Image(systemName: "photo")
                    .font(.system(size: 26))
                    .foregroundStyle(.secondary)
                    .frame(width: width, height: 80)
            }
        case .note:
            NoteSheet(item: item)
                .frame(width: width, height: ClotheslineLayout.photoMaxHeight)
                .clipShape(shape)
        case .link:
            LinkCard(link: item.link, text: item.text)
                .frame(width: width, height: ClotheslineLayout.linkHeight)
                .clipShape(shape)
        }
    }
}

/// El marco de cristal de la tarjeta.
private struct CardGlass: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: ClotheslineLayout.radius, style: .continuous)
        shape
            .fill(.ultraThinMaterial)
            .overlay(shape.fill(Color.black.opacity(0.18)))
            .overlay(
                shape.strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.08)], startPoint: .top, endPoint: .bottom),
                    lineWidth: 0.75
                )
            )
    }
}

/// La pinza que sujeta la tarjeta a la cuerda.
private struct Clothespin: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 3, style: .continuous)
            .fill(LinearGradient(colors: [Color(white: 0.92), Color(white: 0.62)], startPoint: .leading, endPoint: .trailing))
            .frame(width: 9, height: 24)
            .overlay(
                Rectangle()
                    .fill(Color(white: 0.45))
                    .frame(width: 9, height: 1)
                    .offset(y: -3)
            )
            .shadow(color: .black.opacity(0.4), radius: 1.5, y: 1)
    }
}

/// Una nota como una hoja de Notas: arriba, de cuándo es; luego el título y el resto, que se
/// desvanece si no cabe. La esquina de abajo está doblada.
private struct NoteSheet: View {
    let item: ClotheslineItem

    private static let ink = Color(red: 0.16, green: 0.14, blue: 0.1)
    private static let notesYellow = Color(red: 0.98, green: 0.76, blue: 0.16)
    private static let fold: CGFloat = 14

    var body: some View {
        let code = item.looksLikeCode
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Image(systemName: code ? "chevron.left.forwardslash.chevron.right" : "note.text")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(Self.notesYellow)
                Text(code ? "Code" : "Note")
                    .font(.system(size: 9, weight: .semibold))
                Spacer(minLength: 4)
                TimelineView(.everyMinute) { context in
                    Text(Self.age(of: item.date, now: context.date))
                        .font(.system(size: 9, weight: .medium))
                        .monospacedDigit()
                }
            }
            .foregroundStyle(Self.ink.opacity(0.4))

            if code {
                Text(item.text.trimmingCharacters(in: .whitespacesAndNewlines))
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Self.ink.opacity(0.8))
                    .lineSpacing(1.5)
            } else {
                Text(item.title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Self.ink)
                    .lineLimit(2)
                if !item.body.isEmpty {
                    Text(item.body)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Self.ink.opacity(0.6))
                        .lineSpacing(1.5)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // Lo que no cabe se desvanece hacia abajo en vez de cortarse con "…".
        .mask(
            LinearGradient(stops: [.init(color: .black, location: 0.72), .init(color: .clear, location: 0.95)],
                           startPoint: .top, endPoint: .bottom)
        )
        .background(
            LinearGradient(colors: [Color(red: 1, green: 0.995, blue: 0.965), Color(red: 0.985, green: 0.965, blue: 0.91)],
                           startPoint: .top, endPoint: .bottom)
        )
        .overlay(alignment: .bottomTrailing) { DogEar(size: Self.fold) }
        .environment(\.colorScheme, .light)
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

/// La esquina doblada de la hoja: el pliegue con su sombrita y, detrás, el hueco que deja.
private struct DogEar: View {
    let size: CGFloat

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            // El hueco: deja ver el cristal de la tarjeta.
            Triangle(corner: .bottomTrailing)
                .fill(Color.black.opacity(0.55))
            Triangle(corner: .topLeading)
                .fill(LinearGradient(colors: [Color(red: 0.93, green: 0.9, blue: 0.82), Color(red: 0.86, green: 0.82, blue: 0.72)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .shadow(color: .black.opacity(0.25), radius: 1.5, x: -0.5, y: -0.5)
        }
        .frame(width: size, height: size)
    }
}

/// Medio cuadrado, cortado en diagonal de abajo a la izquierda a arriba a la derecha.
private struct Triangle: Shape {
    enum Corner { case topLeading, bottomTrailing }
    let corner: Corner

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: corner == .topLeading ? CGPoint(x: rect.minX, y: rect.minY) : CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// Un link: el sitio en grande y la ruta debajo. La query (casi siempre rastreo) no se muestra.
private struct LinkCard: View {
    let link: URL?
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Image(systemName: "link")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.7))
            Spacer(minLength: 0)
            Text(host)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
            if !path.isEmpty {
                Text(path)
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(2)
                    .truncationMode(.middle)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.white.opacity(0.06))
    }

    private var host: String {
        guard let host = link?.host() else { return text }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    private var path: String {
        guard let path = link?.path(), path != "/" else { return "" }
        return path
    }
}
