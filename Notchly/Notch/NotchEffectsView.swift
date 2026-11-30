import SwiftUI

/// Efectos de luz alrededor del notch, en una ventana transparente a pantalla completa que está
/// debajo del notch y no recibe clics (ver NotchWindowController):
/// - **Onda**: cuando un agente termina, sale del notch un anillo con su forma que se expande por la
///   pantalla y se apaga (doble, como en la referencia).
/// - **Borde de luz**: mientras un agente trabaja, una línea de luz sobre el borde de arriba de la
///   pantalla que baja por el costado del notch, sigue su borde de abajo y vuelve a subir. Es del mismo
///   estilo que la del volumen y el brillo (varios tonos de su color que fluyen, luz que se derrama y
///   humo); late en amarillo si te necesita.
/// - **Nivel**: la línea de luz del volumen, el brillo, la carga, el Caps Lock y el copiado.
/// Todo solo con el light mode prendido (Ajustes → General); apagado, el notch se ve sin luces.
struct NotchEffectsView: View {
    let model: NotchViewModel
    @AppStorage(NotchSettings.lightModeKey) private var lightMode = NotchSettings.lightModeDefault

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                if lightMode {
                    effects(in: proxy.size)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
        }
        .allowsHitTesting(false)
        .animation(.easeInOut(duration: 0.6), value: model.edgeGlow)
        .animation(.easeInOut(duration: 0.3), value: model.level == nil)
        .animation(.easeInOut(duration: 0.3), value: lightMode)
    }

    @ViewBuilder
    private func effects(in screen: CGSize) -> some View {
        if let glow = model.edgeGlow {
            EdgeGlowView(glow: glow, notch: model.bodySize, width: screen.width, resize: model.shapeAnimation)
                .transition(.opacity)
        }
        // Sigue puesta mientras se va: se achica con el notch y se apaga a la vez.
        if let level = model.level, model.state == .closed, level.hasGlow {
            LevelGlowView(fraction: model.glowFraction(for: level),
                          kind: level.kind,
                          capsOn: level.value > 0,
                          muted: level.isMuted,
                          notch: model.levelGlowSize,
                          width: screen.width,
                          resize: model.shapeAnimation)
                // Al silenciar, la línea roja entra sola: no hereda el tramo azul del volumen.
                .id(level.kind == .volume && level.isMuted)
                .opacity(model.isLevelShown && model.isPeekShown ? 1 : 0)
                .animation(NotchAnimation.levelContentOut, value: model.isLevelShown && model.isPeekShown)
                .transition(.opacity)
        }
        ForEach(model.ripples) { ripple in
            RippleView(ripple: ripple, start: ripple.origin, screen: screen)
        }
    }
}

/// Una onda: cuándo empezó y de qué color.
struct NotchRipple: Identifiable, Equatable {
    let id = UUID()
    let color: Color
    /// El tamaño del notch cuando salió: la onda nace con esa forma aunque el notch cambie después
    /// (por ejemplo, al abrirse a mitad de la onda).
    let origin: CGSize
    let start = Date()

    /// Sale rápido, pero con una curva suave.
    static let duration: TimeInterval = 1.2
    /// El resplandor y el contorno siguen un poco después de que pasa el anillo.
    static let lifetime: TimeInterval = 1.6
}

/// El borde de luz: de qué color y si late (te necesita).
struct NotchEdgeGlow: Equatable {
    let color: Color
    let pulses: Bool
}

// MARK: - Onda

private struct RippleView: View {
    let ripple: NotchRipple
    /// El tamaño del notch cuando empieza: la onda nace con su forma.
    let start: CGSize
    let screen: CGSize

    var body: some View {
        TimelineView(.animation) { context in
            let elapsed = context.date.timeIntervalSince(ripple.start)
            Canvas { graphics, size in
                // Tres capas al mismo tiempo: el resplandor que ilumina la pantalla
                // desde el notch, el contorno de la barra de menú y del notch que se enciende fuerte,
                // y el anillo doble.
                bloom(&graphics, size: size, elapsed: elapsed)
                outlineFlash(&graphics, size: size, elapsed: elapsed)
                // Tres líneas finas paralelas: la de afuera es la más brillante y las de
                // adentro van pegadas a una distancia fija (si salieran un instante después, al
                // principio se separarían mucho y parecerían barridas distintas).
                let progress = elapsed / NotchRipple.duration
                draw(&graphics, size: size, progress: progress, strength: 0.3, inset: 24)
                draw(&graphics, size: size, progress: progress, strength: 0.55, inset: 12)
                draw(&graphics, size: size, progress: progress, strength: 1, inset: 0)
            }
        }
    }

    /// La "explosión": la onda sale rápido con forma de cuenco, termina
    /// más ancha que la pantalla y casi hasta abajo, brillante casi hasta el final antes de apagarse.
    /// La curva arranca rápido pero sin brusquedad y frena de a poco.
    private func draw(_ graphics: inout GraphicsContext, size: CGSize, progress: Double, strength: Double,
                      inset: CGFloat) {
        guard progress > 0, progress < 1 else { return }
        // Ease-out suave (seno): sin el tirón del arranque y sin frenar de golpe.
        let grow = sin(progress * .pi / 2)
        // `inset`: la línea de adentro, unos puntos más chica (crece junto con la onda).
        let gap = inset * min(1, grow * 4)
        let width = start.width + (size.width * 1.5 - start.width) * grow - 2 * gap
        let height = start.height + (size.height * 0.92 - start.height) * grow - gap
        let radius = max(0, min(14 + size.width * 0.45 * grow - gap, height, width / 2))
        let path = Self.uShape(centerX: size.width / 2, width: width, height: height, radius: radius)

        let fade = min(1, progress / 0.06) * (1 - pow(progress, 1.8)) * strength

        // Estela: lo que el anillo ya recorrió queda como detrás de un vidrio
        // lechoso, un poco más claro y más pegado al borde. Solo la línea de afuera la deja.
        if inset == 0 {
            var inside = path
            inside.closeSubpath()
            var trail = graphics
            trail.clip(to: inside)
            trail.addFilter(.blur(radius: 50))
            trail.stroke(path, with: .color(ripple.color.opacity(0.22 * fade)), lineWidth: 190)
            trail.fill(inside, with: .color(.white.opacity(0.045 * fade)))
        }

        // La línea en sí: un hilo blanco nítido con un brillo de color muy pegado y un halo suave.
        // Se apaga hacia arriba (cerca de la barra de menú) y brilla más en la curva de abajo.
        let bottom = height
        var halo = graphics
        halo.addFilter(.blur(radius: 10))
        halo.stroke(path, with: Self.fading(ripple.color, 0.4 * fade, bottom: bottom), lineWidth: 12)
        var glow = graphics
        glow.addFilter(.blur(radius: 2.5))
        glow.stroke(path, with: Self.fading(ripple.color, 0.9 * fade, bottom: bottom), lineWidth: 4)
        graphics.stroke(path, with: Self.fading(.white, 0.95 * fade, bottom: bottom), lineWidth: 1.4)
    }

    /// Un color que va de tenue arriba (y = 0) a pleno abajo (`bottom`).
    private static func fading(_ color: Color, _ opacity: Double, bottom: CGFloat) -> GraphicsContext.Shading {
        .linearGradient(Gradient(stops: [
            .init(color: color.opacity(0.2 * opacity), location: 0),
            .init(color: color.opacity(opacity), location: 0.6),
            .init(color: color.opacity(opacity), location: 1),
        ]), startPoint: .zero, endPoint: CGPoint(x: 0, y: max(1, bottom)))
    }

    /// Resplandor: una bruma de luz que nace del notch y baja por la pantalla, más fuerte cerca del
    /// notch. Se enciende de golpe (0,08 s) y se apaga despacio, un poco después del anillo.
    private func bloom(_ graphics: inout GraphicsContext, size: CGSize, elapsed: Double) {
        let progress = elapsed / NotchRipple.lifetime
        guard progress > 0, progress < 1 else { return }
        let strength = min(1, elapsed / 0.08) * pow(1 - progress, 1.6)
        let spread = sin(min(1, elapsed / NotchRipple.duration) * .pi / 2)
        let center = CGPoint(x: size.width / 2, y: start.height)
        let radius = size.height * (0.35 + 0.75 * spread)
        let gradient = Gradient(stops: [
            .init(color: ripple.color.opacity(0.28 * strength), location: 0),
            .init(color: ripple.color.opacity(0.12 * strength), location: 0.45),
            .init(color: ripple.color.opacity(0), location: 1),
        ])
        graphics.fill(Path(CGRect(origin: .zero, size: size)),
                      with: .radialGradient(gradient, center: center, startRadius: 0, endRadius: radius))
    }

    /// El contorno de la barra de menú y del notch (la misma forma del borde de luz del agente) se
    /// enciende como un neón al salir la onda, se queda a pleno medio segundo y se
    /// apaga suave hasta los 1,4 s.
    private func outlineFlash(_ graphics: inout GraphicsContext, size: CGSize, elapsed: Double) {
        guard elapsed > 0, elapsed < 1.4 else { return }
        let out = max(0, (elapsed - 0.5) / 0.9)
        let strength = min(1, elapsed / 0.06) * (1 - out * out * (3 - 2 * out))
        let path = EdgeGlowView.outline(width: size.width, notch: start)
        graphics.neon(path, color: ripple.color, strength: strength)
    }

    /// Una "U" colgando del borde de arriba, como el contorno del notch.
    static func uShape(centerX: CGFloat, width: CGFloat, height: CGFloat, radius: CGFloat) -> Path {
        let left = centerX - width / 2, right = centerX + width / 2
        var path = Path()
        path.move(to: CGPoint(x: left, y: 0))
        path.addLine(to: CGPoint(x: left, y: height - radius))
        path.addArc(tangent1End: CGPoint(x: left, y: height), tangent2End: CGPoint(x: left + radius, y: height), radius: radius)
        path.addLine(to: CGPoint(x: right - radius, y: height))
        path.addArc(tangent1End: CGPoint(x: right, y: height), tangent2End: CGPoint(x: right, y: height - radius), radius: radius)
        path.addLine(to: CGPoint(x: right, y: 0))
        return path
    }
}

// MARK: - Neón

/// La línea de luz (volumen, brillo, el contorno al terminar un agente): un tubo sólido
/// del color, de borde nítido y con el centro apenas más claro, y alrededor un resplandor ancho y
/// casi blanco que aclara lo que hay pegado a la línea y se desvanece en unos 20 pt. Las capas se
/// suman (`plusLighter`): el color sobre el blanco da ese resplandor pálido de neón.
enum NeonLine {
    struct Layer: Identifiable {
        let id: Int
        let blur: CGFloat
        let width: CGFloat
        /// Blanco en lugar del color de la línea.
        let white: Bool
        let opacity: Double

        func color(_ color: Color, strength: Double) -> Color {
            (white ? .white : color).opacity(opacity * strength)
        }
    }

    static let layers: [Layer] = [
        // La luz del color que se derrama por la pantalla.
        Layer(id: 0, blur: 12, width: 26, white: false, opacity: 0.7),
        // El resplandor pálido, casi blanco, pegado a la línea.
        Layer(id: 1, blur: 6, width: 11, white: true, opacity: 0.32),
        // El tubo, del color y de borde nítido.
        Layer(id: 2, blur: 0.5, width: 3.2, white: false, opacity: 1),
        // El centro del tubo, apenas más claro.
        Layer(id: 3, blur: 0.3, width: 1, white: true, opacity: 0.45),
    ]
}

extension GraphicsContext {
    /// Dibuja `path` como una línea de neón (ver NeonLine).
    func neon(_ path: Path, color: Color, strength: Double, width: CGFloat = 1) {
        guard strength > 0 else { return }
        var context = self
        context.blendMode = .plusLighter
        for layer in NeonLine.layers {
            var g = context
            g.addFilter(.blur(radius: layer.blur * width))
            g.stroke(path, with: .color(layer.color(color, strength: strength)),
                     style: StrokeStyle(lineWidth: layer.width * width, lineCap: .round, lineJoin: .round))
        }
    }
}

// MARK: - Borde de luz

private struct EdgeGlowView: View {
    let glow: NotchEdgeGlow
    /// El cuerpo del notch cerrado (con sus alas, si están): la línea rodea esa forma.
    let notch: CGSize
    let width: CGFloat
    /// Con qué movimiento cambia el contorno: el mismo que está usando la forma negra.
    let resize: Animation

    var body: some View {
        let palette = LightFlow.tones(of: glow.color)
        ZStack {
            LevelSmokeView(screenWidth: width, notch: notch, progress: 1, color: palette[1])
            TimelineView(.animation) { context in
                let time = context.date.timeIntervalSinceReferenceDate
                // Si te necesita, la luz late.
                let pulse = glow.pulses ? 0.45 + 0.55 * (sin(time * 4) + 1) / 2 : 1
                let colors = LightFlow.gradient(palette, notch: notch, width: width, at: time)
                ZStack {
                    // La luz que se derrama por la pantalla, ancha y suave.
                    LitLine(screenWidth: width, notch: notch, progress: 1)
                        .stroke(colors.opacity(0.35),
                                style: StrokeStyle(lineWidth: 44, lineCap: .round, lineJoin: .round))
                        .blur(radius: 26)
                        .blendMode(.plusLighter)
                    ForEach(NeonLine.layers) { layer in
                        LitLine(screenWidth: width, notch: notch, progress: 1)
                            .stroke(layer.white ? AnyShapeStyle(Color.white.opacity(layer.opacity))
                                                : AnyShapeStyle(colors.opacity(layer.opacity)),
                                    style: StrokeStyle(lineWidth: layer.width, lineCap: .round, lineJoin: .round))
                            .blur(radius: layer.blur)
                            .blendMode(.plusLighter)
                    }
                }
                .opacity(pulse)
            }
        }
        .compositingGroup()
        // Mientras trabaja, la luz va un poco más baja; si te necesita, a todo su brillo.
        .opacity(glow.pulses ? 1 : Self.workingBrightness)
        .frame(width: width, height: notch.height + 90, alignment: .top)
        .animation(resize, value: notch)
    }

    /// Qué tanto brilla la luz del agente trabajando (1 = como antes).
    private static let workingBrightness: Double = 0.78

    /// El borde de arriba de la pantalla y, en el medio, el contorno del notch: baja por un costado
    /// (con la curva de la oreja), sigue el borde de abajo (con sus esquinas redondeadas) y vuelve a
    /// subir. Va 1,5 pt por fuera del notch, para que la línea no quede tapada por él.
    static func outline(width: CGFloat, notch: CGSize) -> Path {
        let gap: CGFloat = 1.5
        let top: CGFloat = 1.5
        let ear = NotchGeometry.closedRadii.top
        let radius = NotchGeometry.closedRadii.bottom + gap
        let left = width / 2 - notch.width / 2 - gap
        let right = width / 2 + notch.width / 2 + gap
        let bottom = notch.height + gap

        var path = Path()
        path.move(to: CGPoint(x: 0, y: top))
        path.addLine(to: CGPoint(x: left - ear, y: top))
        path.addQuadCurve(to: CGPoint(x: left, y: top + ear), control: CGPoint(x: left, y: top))
        path.addLine(to: CGPoint(x: left, y: bottom - radius))
        path.addArc(tangent1End: CGPoint(x: left, y: bottom), tangent2End: CGPoint(x: left + radius, y: bottom), radius: radius)
        path.addLine(to: CGPoint(x: right - radius, y: bottom))
        path.addArc(tangent1End: CGPoint(x: right, y: bottom), tangent2End: CGPoint(x: right, y: bottom - radius), radius: radius)
        path.addLine(to: CGPoint(x: right, y: top + ear))
        path.addQuadCurve(to: CGPoint(x: right + ear, y: top), control: CGPoint(x: right, y: top))
        path.addLine(to: CGPoint(x: width, y: top))
        return path
    }
}

// MARK: - Luz que fluye

/// Lo que comparten la luz del nivel (volumen, brillo, carga) y la del agente: varios tonos que se
/// deslizan despacio a lo largo de la línea.
enum LightFlow {
    /// Cuánto tardan los colores en recorrer una vuelta.
    static let period: TimeInterval = 6

    /// El degradado en una franja centrada en el notch (fuera de ella, el color del borde) y que se
    /// desliza hacia la derecha. Mide dos vueltas de la paleta, así la franja siempre queda cubierta.
    /// El primer y el último color de `palette` son iguales, para que se repita sin cortes.
    static func gradient(_ palette: [Color], notch: CGSize, width: CGFloat, at time: TimeInterval) -> LinearGradient {
        let band = (notch.width + 360) / width
        let phase = (time / period).truncatingRemainder(dividingBy: 1)
        let start = 0.5 - band / 2 - band * phase
        return LinearGradient(colors: palette + palette.dropFirst(),
                              startPoint: UnitPoint(x: start, y: 0),
                              endPoint: UnitPoint(x: start + 2 * band, y: 0))
    }

    /// Los tonos del color de un agente: él mismo y sus vecinos en el círculo cromático, como los
    /// tonos del volumen (celeste, azul, índigo) o del brillo (amarillo, naranja, rosa). Un color sin
    /// matiz (el blanco de Codex y Cursor) varía entre blanco, azulado y cálido.
    static func tones(of color: Color) -> [Color] {
        guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return Array(repeating: color, count: 5) }
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        rgb.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)

        if saturation < 0.15 {
            let base = Color(white: Double(brightness))
            return [base, Color(red: 0.78, green: 0.86, blue: 1), Color(red: 1, green: 0.93, blue: 0.82),
                    Color(red: 0.86, green: 0.92, blue: 1), base]
        }
        // Más vivos que el color del agente: sobre la pantalla, la luz suma blanco y lo apagaría.
        func tone(_ shift: CGFloat, _ lighter: CGFloat = 0) -> Color {
            let shifted = hue + shift
            return Color(hue: Double(shifted - shifted.rounded(.down)),
                         saturation: Double(min(1, saturation * 1.4 * (1 - lighter * 0.15))),
                         brightness: 1)
        }
        return [tone(0), tone(-0.035), tone(0.04, 0.5), tone(0.02, 1), tone(0)]
    }
}

// MARK: - Volumen y brillo

/// El nivel de volumen, brillo o carga, o un aviso de Caps Lock o de copiado, como una línea de neón
/// (NeonLine) con la misma forma que el borde de luz del agente (EdgeGlowView.outline): el borde de
/// arriba de la pantalla y, en el medio, el contorno del notch con sus alas. En un nivel se enciende
/// de izquierda a derecha: 0 % es el extremo izquierdo y 100 % el derecho. Caps Lock y copiado
/// encienden el recorrido entero. Una pista tenue marca el recorrido completo. Como en Glance, la luz
/// no es de un solo color: varios tonos fluyen despacio a lo largo de la línea (fríos para el volumen,
/// cálidos para el brillo, verdes para la carga, ámbar o plata para el Caps Lock, lila para copiar) y
/// se derraman hacia abajo por la pantalla. Al silenciar, el contorno entero aparece en rojo.
/// Al conectar el cargador, la luz se llena desde cero hasta la carga.
private struct LevelGlowView: View {
    let fraction: Double
    let kind: NotchLevel.Kind
    /// Caps Lock encendido. Solo cambia el color de ese aviso.
    let capsOn: Bool
    /// Volumen en silencio: la línea es roja y ocupa todo el contorno, sin seguir el nivel.
    let muted: Bool
    let notch: CGSize
    let width: CGFloat
    /// Con qué movimiento cambia el contorno: el mismo que está usando la forma negra.
    let resize: Animation

    /// El primero y el último son iguales, para que el degradado se repita sin cortes.
    private var palette: [Color] {
        switch kind {
        case .volume where muted:
            [Color(red: 1, green: 0.16, blue: 0.2), Color(red: 0.92, green: 0.05, blue: 0.12),
             Color(red: 1, green: 0.28, blue: 0.24), Color(red: 0.85, green: 0.04, blue: 0.16),
             Color(red: 1, green: 0.16, blue: 0.2)]
        case .volume:
            // Solo azules (del celeste al azul eléctrico), sin el violeta ni el rosa de antes.
            [Color(red: 0.12, green: 0.62, blue: 1), Color(red: 0.1, green: 0.38, blue: 1),
             Color(red: 0.28, green: 0.5, blue: 1), Color(red: 0.05, green: 0.72, blue: 1),
             Color(red: 0.12, green: 0.62, blue: 1)]
        case .brightness:
            [Color(red: 1, green: 0.8, blue: 0.25), Color(red: 1, green: 0.5, blue: 0.1),
             Color(red: 1, green: 0.3, blue: 0.45), Color(red: 1, green: 0.55, blue: 0.2),
             Color(red: 1, green: 0.8, blue: 0.25)]
        case .lowBattery:
            [Color(red: 1, green: 0.25, blue: 0.2), Color(red: 1, green: 0.4, blue: 0.2),
             Color(red: 1, green: 0.2, blue: 0.4), Color(red: 1, green: 0.35, blue: 0.25),
             Color(red: 1, green: 0.25, blue: 0.2)]
        case .lowPower:
            [Color(red: 1, green: 0.85, blue: 0.2), Color(red: 1, green: 0.7, blue: 0.15),
             Color(red: 1, green: 0.92, blue: 0.4), Color(red: 1, green: 0.75, blue: 0.2),
             Color(red: 1, green: 0.85, blue: 0.2)]
        case .charge:
            [Color(red: 0.45, green: 1, blue: 0.55), Color(red: 0.15, green: 0.92, blue: 0.7),
             Color(red: 0.55, green: 1, blue: 0.35), Color(red: 0.25, green: 0.85, blue: 1),
             Color(red: 0.45, green: 1, blue: 0.55)]
        case .capsLock where capsOn:
            // Ámbar de una tecla encendida: más blanco que el brillo, para no confundirse con él.
            [Color(red: 1, green: 0.93, blue: 0.62), Color(red: 1, green: 0.78, blue: 0.28),
             Color(red: 1, green: 0.88, blue: 0.45), Color(red: 0.98, green: 0.7, blue: 0.32),
             Color(red: 1, green: 0.93, blue: 0.62)]
        case .capsLock:
            // Al apagarlo la luz sigue el contorno, en plata fría.
            [Color(red: 0.72, green: 0.82, blue: 1), Color(red: 0.55, green: 0.68, blue: 0.95),
             Color(red: 0.82, green: 0.88, blue: 1), Color(red: 0.62, green: 0.74, blue: 1),
             Color(red: 0.72, green: 0.82, blue: 1)]
        case .copiedText, .copiedImage:
            [Color(red: 0.82, green: 0.78, blue: 1), Color(red: 0.62, green: 0.55, blue: 1),
             Color(red: 0.9, green: 0.88, blue: 1), Color(red: 0.72, green: 0.8, blue: 1),
             Color(red: 0.82, green: 0.78, blue: 1)]
        }
    }

    var body: some View {
        // `progress` es animable: SwiftUI vuelve a dibujar la línea en cada punto del recorrido,
        // también dentro del TimelineView. Si no, al silenciar la luz saltaría al inicio.
        TravelingLevelGlow(progress: fraction, palette: palette, notch: notch, width: width)
            // El contorno acompaña al notch cuando cambia de tamaño (ancho, o alto con la fila de la
            // canción), con el mismo movimiento.
            .animation(resize, value: notch)
            // El volumen y el brillo se deslizan hasta el nivel nuevo. La carga se llena desde el
            // modelo (`chargeProgress`) y el silencio aparece ya en rojo: este resorte no debe
            // pisarlos, por eso su valor no cambia en esos casos.
            .animation(.spring(response: 0.35, dampingFraction: 0.9),
                       value: kind == .charge || (kind == .volume && muted) ? 0 : fraction)
    }
}

/// Dibuja la luz en `progress`. Al animarlo, el cuerpo se ejecuta con los valores intermedios y la
/// punta se ve avanzar o volver.
private struct TravelingLevelGlow: View, Animatable {
    var progress: Double
    let palette: [Color]
    var notch: CGSize
    let width: CGFloat

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let level = max(0.001, min(1, progress))
        ZStack {
            LevelSmokeView(screenWidth: width, notch: notch, progress: level, color: palette[1])
            LitLine(screenWidth: width, notch: notch, progress: 1)
                .stroke(.white.opacity(0.1), lineWidth: 1.5)
            TimelineView(.animation) { context in
                let colors = flowingGradient(at: context.date.timeIntervalSinceReferenceDate)
                ZStack {
                    // La luz que se derrama por la pantalla, ancha y suave.
                    LitLine(screenWidth: width, notch: notch, progress: level)
                        .stroke(colors.opacity(0.35),
                                style: StrokeStyle(lineWidth: 44, lineCap: .round, lineJoin: .round))
                        .blur(radius: 26)
                        .blendMode(.plusLighter)
                    ForEach(NeonLine.layers) { layer in
                        LitLine(screenWidth: width, notch: notch, progress: level)
                            .stroke(layer.white ? AnyShapeStyle(Color.white.opacity(layer.opacity))
                                                : AnyShapeStyle(colors.opacity(layer.opacity)),
                                    style: StrokeStyle(lineWidth: layer.width, lineCap: .round, lineJoin: .round))
                            .blur(radius: layer.blur)
                            .blendMode(.plusLighter)
                    }
                }
            }
        }
        .compositingGroup()
        .frame(width: width, height: notch.height + 90, alignment: .top)
    }

    private func flowingGradient(at time: TimeInterval) -> LinearGradient {
        LightFlow.gradient(palette, notch: notch, width: width, at: time)
    }
}

/// Humo tenue que sale del tramo encendido: volutas que nacen sobre la luz (más seguido cerca de la
/// punta), se alejan del borde ondulando, crecen y se apagan. No guarda estado: cada voluta se
/// calcula a partir del tiempo, y renace en otro punto al terminar su vida.
private struct LevelSmokeView: View, Animatable {
    let screenWidth: CGFloat
    var notch: CGSize
    /// Ya viene interpolado desde `TravelingLevelGlow`: si también se animara aquí, iría retrasado.
    let progress: Double
    let color: Color

    nonisolated var animatableData: CGSize.AnimatableData {
        get { notch.animatableData }
        set { notch.animatableData = newValue }
    }

    private static let count = 28
    private static let lifetime: Double = 2.4

    var body: some View {
        let line = EdgeGlowView.outline(width: screenWidth, notch: notch)
        let progress = progress
        TimelineView(.animation) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            Canvas { graphics, _ in
                guard progress > 0.01 else { return }
                graphics.addFilter(.blur(radius: 3))
                graphics.blendMode = .plusLighter
                for index in 0..<Self.count {
                    let age = time / Self.lifetime + Self.random(index, 0)
                    let cycle = floor(age)
                    let phase = age - cycle
                    let seed = Int(cycle) &* 31 &+ index
                    // La raíz cuadrada carga las volutas hacia la punta de la luz.
                    let along = progress * Self.random(seed, 1).squareRoot()
                    guard let birth = line.trimmedPath(from: 0, to: max(0.001, along)).currentPoint else { continue }
                    let sway = sin(time * 1.7 + Self.random(seed, 2) * 2 * .pi) * 3 * phase
                    let drift = (Self.random(seed, 3) - 0.5) * 10 * phase
                    let rise = (6 + 10 * Self.random(seed, 4)) * phase
                    let size = 3 + 9 * phase
                    let puff = CGRect(x: birth.x + sway + drift - size / 2, y: birth.y + rise - size / 2,
                                      width: size, height: size)
                    graphics.fill(Path(ellipseIn: puff), with: .color(color.opacity(sin(.pi * phase) * 0.22)))
                }
            }
        }
        .allowsHitTesting(false)
    }

    /// Un número entre 0 y 1, siempre el mismo para el mismo par.
    private static func random(_ a: Int, _ b: Int) -> Double {
        var hash = (UInt64(bitPattern: Int64(a)) &* 0x9E37_79B9_7F4A_7C15) ^ (UInt64(b) &* 0xBF58_476D_1CE4_E5B9)
        hash ^= hash >> 31
        hash = hash &* 0x94D0_49BB_1331_11EB
        hash ^= hash >> 29
        return Double(hash % 10_000) / 10_000
    }
}

/// El tramo encendido del contorno. `progress` ya viene interpolado; el ancho del notch sí se anima
/// aquí, para que el contorno se achique o se agrande con la forma negra.
private struct LitLine: Shape {
    let screenWidth: CGFloat
    var notch: CGSize
    let progress: Double

    var animatableData: CGSize.AnimatableData {
        get { notch.animatableData }
        set { notch.animatableData = newValue }
    }

    func path(in rect: CGRect) -> Path {
        EdgeGlowView.outline(width: screenWidth, notch: notch)
            .trimmedPath(from: 0, to: max(0.001, min(1, progress)))
    }
}
