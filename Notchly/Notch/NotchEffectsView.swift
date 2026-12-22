import AppKit
import SwiftUI

/// Efectos de luz alrededor del notch, en una ventana transparente a pantalla completa que está
/// debajo del notch y no recibe clics (ver NotchWindowController):
/// - **Onda**: cuando un agente termina, sale del notch un anillo con su forma que se expande por la
///   pantalla y se apaga (doble, como en la referencia).
/// - **Borde de luz**: mientras un agente trabaja, una línea de luz sobre el borde de arriba de la
///   pantalla que baja por el costado del notch, sigue su borde de abajo y vuelve a subir. Es del mismo
///   estilo que la del volumen y el brillo (varios tonos de su color que fluyen, luz que se derrama y
///   humo); late en amarillo si te necesita.
/// - **Nivel**: la línea de luz del volumen, el brillo y la carga.
/// - **Aviso**: Caps Lock, copiar, pegar, Shift y silencio (NoticeLight.swift).
/// - **Bienvenida**: al abrir la app, un destello recorre el contorno de la tarjeta (NoticeLight.swift).
/// - **Dictado**: la luz que se mueve con tu voz (DictationNotchView.swift).
/// - **Límite de uso**: la luz del color del aviso recorre la tarjeta del límite de un agente.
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
        .animation(.easeInOut(duration: 0.3), value: model.level == nil)
        .animation(.easeInOut(duration: 0.3), value: lightMode)
    }

    @ViewBuilder
    private func effects(in screen: CGSize) -> some View {
        // La luz del agente no se corta cuando llega un nivel: se queda mientras se apaga, siguiendo
        // el ensanchado del notch, y se cruza con la luz del volumen o del brillo que entra.
        // Con las esquinas de la forma de ahora: la tarjeta del límite o de la bienvenida son más
        // redondas que el notch cerrado, y con las del notch la línea se salía en las esquinas.
        AgentGlowLayer(glow: model.edgeGlow,
                       notch: model.level == nil ? model.bodySize : model.levelGlowSize,
                       radii: model.level == nil ? GlowRadii(model.radii) : GlowRadii(NotchGeometry.closedRadii),
                       width: screen.width,
                       resize: model.shapeAnimation)
        // El dictado: mientras dura, la luz del agente se apaga y queda solo la suya.
        DictationGlowLayer(phase: model.state == .closed && model.isPeekShown ? model.dictation : nil,
                           notch: model.bodySize,
                           radii: GlowRadii(model.radii),
                           width: screen.width,
                           resize: model.shapeAnimation)
        // Los avisos de un instante y la bienvenida: la luz recorre el contorno del notch ensanchado.
        let welcome = model.showsWelcome && model.state == .closed
        let glowShape = GlowShape(size: welcome ? model.bodySize : model.levelGlowSize,
                                  top: welcome ? model.radii.top : NotchGeometry.closedRadii.top,
                                  bottom: welcome ? model.radii.bottom : NotchGeometry.closedRadii.bottom)
        let glowShown = (model.isLevelShown || welcome) && model.isPeekShown
        NoticeGlowView(level: model.state == .closed && model.level?.usesNoticeGlow == true ? model.level : nil,
                       notch: glowShape.size,
                       width: screen.width,
                       start: welcome ? model.welcomeStart : model.noticeStart,
                       isWelcome: welcome,
                       ear: glowShape.top,
                       corner: glowShape.bottom)
            .animation(model.shapeAnimation, value: glowShape)
            .opacity(glowShown ? 1 : 0)
            .animation(NotchAnimation.levelContentOut, value: glowShown)
        // El límite de uso de un agente: la luz del color del aviso recorre el contorno de la tarjeta y se
        // queda latiendo mientras se lee. La bienvenida tiene prioridad (la tarjeta es la suya).
        let usageShown = model.state == .closed && model.isPeekShown && model.usageCard != nil && !model.showsWelcome
        NoticeGlowView(level: nil,
                       notch: model.bodySize,
                       width: screen.width,
                       start: model.usageGlowStart,
                       ear: model.radii.top,
                       corner: model.radii.bottom,
                       usage: model.usageGlow)
            .animation(model.shapeAnimation, value: model.bodySize)
            .opacity(usageShown ? 1 : 0)
            .animation(NotchAnimation.levelContentOut, value: usageShown)
        // Canción nueva: un destello del color del álbum por el contorno, que sigue al notch mientras
        // crece con la fila de la canción.
        NoticeGlowView(level: nil,
                       notch: model.levelGlowSize,
                       width: screen.width,
                       start: model.trackLightStart,
                       trackTint: model.music.accentColor)
            .animation(model.shapeAnimation, value: model.levelGlowSize)
            .opacity(model.state == .closed && model.isPeekShown ? 1 : 0)
        // Sigue puesta mientras se va: se achica con el notch y se apaga a la vez.
        if let level = model.level, model.state == .closed, level.hasGlow, !level.usesNoticeGlow {
            LevelGlowView(fraction: model.glowFraction(for: level),
                          kind: level.kind,
                          capsOn: level.value > 0,
                          muted: level.isMuted,
                          notch: model.levelGlowSize,
                          width: screen.width,
                          resize: model.shapeAnimation)
                .opacity(model.isLevelShown && model.isPeekShown ? 1 : 0)
                // Entra rápido y se va más despacio: mientras vuelve la luz del agente, las dos se
                // solapan y nunca queda la pantalla sin luz.
                .animation(model.isLevelShown && model.isPeekShown ? NotchAnimation.levelContentOut
                                                                   : .easeIn(duration: 0.4),
                           value: model.isLevelShown && model.isPeekShown)
                .transition(.opacity)
        }
        ForEach(model.ripples) { ripple in
            RippleView(ripple: ripple, notch: model.bodySize, screen: screen)
                .animation(model.shapeAnimation, value: model.bodySize)
        }
    }
}

/// La forma del contorno de luz de los avisos y la bienvenida: tamaño y radios de las esquinas.
private struct GlowShape: Equatable {
    var size: CGSize
    var top: CGFloat
    var bottom: CGFloat
}

/// Una onda: cuándo empezó y de qué color.
struct NotchRipple: Identifiable, Equatable {
    let id = UUID()
    let color: Color
    /// El tamaño del notch cuando salió: la onda nace con esa forma aunque el notch cambie después
    /// (por ejemplo, al abrirse a mitad de la onda).
    let origin: CGSize
    let start = Date()

    /// El centro de las líneas: el mismo color con bastante luz, casi blanco.
    var core: Color {
        let base = NSColor(color).usingColorSpace(.sRGB)
        return base?.blended(withFraction: 0.5, of: .white).map(Color.init(nsColor:)) ?? color
    }

    /// Lo que tarda en cruzar la pantalla y salir por abajo (antes 1,3 s: se sentía lenta).
    static let duration: TimeInterval = 0.8
    /// El contorno del notch queda encendido un rato después de que pasa el anillo.
    static let lifetime: TimeInterval = 1.9
    /// Desde cuándo el contorno empieza a apagarse (la misma proporción de la vida de siempre).
    static let outlineFadeStart: TimeInterval = lifetime * 0.61
}

/// El borde de luz: de qué color y si late (te necesita).
struct NotchEdgeGlow: Equatable {
    let color: Color
    let pulses: Bool
    /// Es la luz de varios proveedores: usa los azules de la luz del volumen, que son los de
    /// su misma familia y tan intensos como las demás. Un azul solo, aunque sea el mismo, se ve menos
    /// vivo que un naranja (pesa menos a la vista), y por eso no sale de `LightFlow.tones`.
    var isMascot = false
    /// Los colores del logo del agente, si tiene varios (ver `AgentKind.lightPalette`).
    var palette: [Color]? = nil
}

// MARK: - Onda

private struct RippleView: View, Animatable {
    let ripple: NotchRipple
    /// El notch de ahora: el contorno encendido lo sigue si cambia de tamaño.
    var notch: CGSize
    let screen: CGSize

    nonisolated var animatableData: CGSize.AnimatableData {
        get { notch.animatableData }
        set { notch.animatableData = newValue }
    }

    var body: some View {
        TimelineView(.animation) { context in
            let elapsed = context.date.timeIntervalSince(ripple.start)
            Canvas { graphics, size in
                // Al mismo tiempo: un resplandor suave desde el notch, el contorno de la barra de
                // menú y del notch que se enciende fuerte, y el anillo.
                bloom(&graphics, size: size, elapsed: elapsed)
                ring(&graphics, size: size, elapsed: elapsed)
                outlineFlash(&graphics, size: size, elapsed: elapsed)
            }
        }
    }

    /// La "explosión": un anillo en forma de cuenco, que nace pegado al notch con su ancho, baja a
    /// velocidad casi constante y se ensancha cada vez más rápido hasta salirse de la pantalla por
    /// los lados y por abajo. Son tres hilos finos paralelos (casi blancos en el centro) con un resplandor
    /// tenue pegado a la línea; por dentro queda oscuro. Medido sobre un video de Glance (el notch de
    /// regla): al principio mide lo mismo que el notch, a los ~0,13 s 1,4 veces y sigue creciendo.
    private func ring(_ graphics: inout GraphicsContext, size: CGSize, elapsed: Double) {
        let progress = elapsed / NotchRipple.duration
        guard progress > 0, progress < 1 else { return }
        let start = CGSize(width: notch.width * 1.1, height: notch.height + 22)
        let width = start.width + (size.width * 1.4 - start.width) * pow(progress, 1.5)
        let bottom = start.height + (size.height * 1.15 - start.height) * progress
        // Casi la mitad del ancho: el fondo es una curva continua, no un rectángulo de esquinas.
        let radius = width * 0.42
        let out = max(0, (progress - 0.72) / 0.28)
        let strength = min(1, progress / 0.05) * (1 - out * out * (3 - 2 * out))
        // Los hilos de adentro se separan apenas sale.
        let apart = min(1, progress * 5)

        func path(inset: CGFloat) -> Path {
            Self.bowl(centerX: size.width / 2, width: width - 2 * inset * apart, bottom: bottom - inset * apart,
                      radius: radius - inset * apart)
        }
        let outer = path(inset: 0)

        func stroke(_ path: Path, _ color: Color, _ opacity: Double, width: CGFloat, blur: CGFloat,
                    in context: GraphicsContext) {
            var g = context
            g.addFilter(.blur(radius: blur))
            g.stroke(path, with: Self.fading(color, opacity * strength, bottom: bottom),
                     style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
        }

        // El velo, apenas: por dentro, pegado al borde y desvanecido hacia el notch.
        var inside = outer
        inside.closeSubpath()
        var veil = graphics
        veil.clip(to: inside)
        stroke(outer, ripple.color, 0.14, width: 150, blur: 45, in: veil)
        stroke(outer, ripple.core, 0.05, width: 70, blur: 24, in: veil)

        // El resplandor pegado a la línea y la banda tenue entre los dos primeros hilos.
        stroke(outer, ripple.color, 0.6, width: 34, blur: 15, in: graphics)
        stroke(path(inset: 14), ripple.color, 0.3, width: 14, blur: 3, in: graphics)

        // Tres hilos finos y nítidos; el de afuera el más brillante, el centro casi blanco.
        stroke(outer, ripple.color, 0.9, width: 6, blur: 2.5, in: graphics)
        stroke(outer, ripple.core, 1, width: 2.4, blur: 0.6, in: graphics)
        stroke(path(inset: 14), ripple.color, 0.7, width: 4.5, blur: 2, in: graphics)
        stroke(path(inset: 14), ripple.core, 0.85, width: 1.6, blur: 0.6, in: graphics)
        stroke(path(inset: 26), ripple.color, 0.45, width: 3, blur: 1.5, in: graphics)
        stroke(path(inset: 26), ripple.core, 0.5, width: 1.1, blur: 0.5, in: graphics)

        // Destellos donde la luz se concentra, como en la referencia: la línea no brilla pareja.
        stroke(outer.trimmedPath(from: 0.27, to: 0.37), ripple.core, 0.8, width: 6, blur: 3, in: graphics)
        stroke(outer.trimmedPath(from: 0.46, to: 0.53), ripple.core, 0.5, width: 5, blur: 3, in: graphics)
        stroke(outer.trimmedPath(from: 0.67, to: 0.72), ripple.core, 0.5, width: 5, blur: 3, in: graphics)
    }

    /// Un color que va de tenue arriba (y = 0) a pleno abajo (`bottom`).
    private static func fading(_ color: Color, _ opacity: Double, bottom: CGFloat) -> GraphicsContext.Shading {
        .linearGradient(Gradient(stops: [
            .init(color: color.opacity(0.4 * opacity), location: 0),
            .init(color: color.opacity(opacity), location: 0.65),
            .init(color: color.opacity(opacity), location: 1),
        ]), startPoint: .zero, endPoint: CGPoint(x: 0, y: max(1, bottom)))
    }

    /// Resplandor: una bruma de luz que nace del notch y baja por la pantalla, más fuerte cerca del
    /// notch. Se enciende de golpe (0,08 s) y se apaga con el anillo.
    private func bloom(_ graphics: inout GraphicsContext, size: CGSize, elapsed: Double) {
        let progress = elapsed / (NotchRipple.duration * 1.3)
        guard progress > 0, progress < 1 else { return }
        let strength = min(1, elapsed / 0.08) * pow(1 - progress, 1.6)
        let spread = sin(min(1, elapsed / NotchRipple.duration) * .pi / 2)
        let center = CGPoint(x: size.width / 2, y: notch.height)
        let radius = size.height * (0.3 + 0.6 * spread)
        let gradient = Gradient(stops: [
            .init(color: ripple.color.opacity(0.18 * strength), location: 0),
            .init(color: ripple.color.opacity(0.07 * strength), location: 0.45),
            .init(color: ripple.color.opacity(0), location: 1),
        ])
        graphics.fill(Path(CGRect(origin: .zero, size: size)),
                      with: .radialGradient(gradient, center: center, startRadius: 0, endRadius: radius))
    }

    /// El contorno de la barra de menú y del notch (la misma forma del borde de luz del agente) se
    /// enciende como un neón al salir la onda, se queda a pleno y se apaga suave al final.
    private func outlineFlash(_ graphics: inout GraphicsContext, size: CGSize, elapsed: Double) {
        guard elapsed > 0, elapsed < NotchRipple.lifetime else { return }
        let out = max(0, (elapsed - NotchRipple.outlineFadeStart) / (NotchRipple.lifetime - NotchRipple.outlineFadeStart))
        let strength = min(1, elapsed / 0.06) * (1 - out * out * (3 - 2 * out))
        let path = EdgeGlowView.outline(width: size.width, notch: notch)
        graphics.neon(path, color: ripple.color, strength: strength)
        var core = graphics
        core.addFilter(.blur(radius: 0.6))
        core.stroke(path, with: .color(ripple.core.opacity(0.9 * strength)),
                    style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
    }

    /// Una "U" colgando del borde de arriba, con las esquinas largas y continuas.
    static func bowl(centerX: CGFloat, width: CGFloat, bottom: CGFloat, radius: CGFloat) -> Path {
        let width = max(0, width), bottom = max(0, bottom)
        let rx = max(0, min(radius * 1.2, width / 2)), ry = max(0, min(radius, bottom))
        let left = centerX - width / 2, right = centerX + width / 2
        var path = Path()
        path.move(to: CGPoint(x: left, y: 0))
        path.addLine(to: CGPoint(x: left, y: bottom - ry))
        path.addCurve(to: CGPoint(x: left + rx, y: bottom), control1: CGPoint(x: left, y: bottom - ry * 0.35),
                      control2: CGPoint(x: left + rx * 0.4, y: bottom))
        path.addLine(to: CGPoint(x: right - rx, y: bottom))
        path.addCurve(to: CGPoint(x: right, y: bottom - ry), control1: CGPoint(x: right - rx * 0.4, y: bottom),
                      control2: CGPoint(x: right, y: bottom - ry * 0.35))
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

/// El borde de luz del agente, con entrada y salida suaves. Cuando `glow` pasa a `nil` (el agente
/// terminó, o llegó un nivel de volumen o brillo), la luz sigue montada mientras se apaga, en vez de
/// desmontarse de golpe: así se cruza con la que entra, sin un hueco sin luz entre las dos.
private struct AgentGlowLayer: View {
    let glow: NotchEdgeGlow?
    let notch: CGSize
    let radii: GlowRadii
    let width: CGFloat
    let resize: Animation

    /// La última luz que hubo, para seguir dibujándola mientras se apaga.
    @State private var held: NotchEdgeGlow?
    @State private var releaseTask: Task<Void, Never>?

    /// Se va suave; al volver entra rápido, para cubrir a la luz del nivel que se apaga.
    private static let fadeOut = Animation.easeInOut(duration: 0.4)
    private static let fadeIn = Animation.easeOut(duration: 0.4)

    var body: some View {
        ZStack {
            if let shown = glow ?? held {
                EdgeGlowView(glow: shown, notch: notch, radii: radii, width: width, resize: resize)
                    .opacity(glow == nil ? 0 : 1)
                    .transition(.opacity)
            }
        }
        .animation(glow == nil ? Self.fadeOut : Self.fadeIn, value: glow == nil)
        .onAppear { held = glow }
        .onChange(of: glow) { _, new in
            releaseTask?.cancel()
            if let new {
                held = new
            } else {
                releaseTask = Task {
                    try? await Task.sleep(for: .milliseconds(500))
                    if !Task.isCancelled { held = nil }
                }
            }
        }
    }
}

struct EdgeGlowView: View {
    let glow: NotchEdgeGlow
    /// El cuerpo del notch cerrado (con sus alas, si están): la línea rodea esa forma.
    let notch: CGSize
    /// Las esquinas de esa forma.
    let radii: GlowRadii
    let width: CGFloat
    /// Con qué movimiento cambia el contorno: el mismo que está usando la forma negra.
    let resize: Animation

    /// La luz que ya está quieta: esa la anima macOS (`AgentLightLayer`).
    @State private var settled: AgentLightLayer.Config?
    /// Lo que espera desde el último cambio: más que el movimiento más largo de la forma.
    private static let settleDelay: Duration = .milliseconds(1200)

    var body: some View {
        let palette = glow.isMascot
            ? LightFlow.teamPalette
            : glow.palette ?? LightFlow.tones(of: glow.color)
        let config = AgentLightLayer.Config(palette: palette, pulses: glow.pulses,
                                            brightness: glow.pulses ? 1 : Self.workingBrightness,
                                            notch: notch, radii: radii,
                                            size: CGSize(width: width, height: notch.height + 90))
        let isSettled = settled == config
        ZStack(alignment: .top) {
            // Sigue montada (en pausa y sin verse) para que, al cambiar el notch, parta de la forma de antes.
            live(palette, paused: isSettled)
                .opacity(isSettled ? 0 : 1)
            if isSettled {
                AgentLightLayer(config: config)
                    .frame(width: config.size.width, height: config.size.height)
                    .transition(.identity)
            }
        }
        // El cambio entre las dos es en un solo cuadro.
        .transaction { $0.animation = nil }
        .task(id: config) {
            try? await Task.sleep(for: Self.settleDelay)
            if !Task.isCancelled { settled = config }
        }
    }

    /// La luz dibujada cuadro a cuadro: mientras el notch cambia de forma o de color.
    private func live(_ palette: [Color], paused: Bool) -> some View {
        ZStack {
            // La luz y su humo, con el mismo reloj: con uno cada uno, la ventana se redibujaba el doble.
            // Superpuestos a propósito: sueltos en el TimelineView, SwiftUI los apila uno debajo del otro.
            AwakeTimeline(minimumInterval: LightFlow.frameInterval, paused: paused) { date in
                let time = date.timeIntervalSinceReferenceDate
                // Si te necesita, la luz late.
                let pulse = glow.pulses ? 0.45 + 0.55 * (sin(time * 4) + 1) / 2 : 1
                let colors = LightFlow.gradient(palette, notch: notch, width: width, at: time)
                ZStack {
                    SmokeCanvas(screenWidth: width, notch: notch, radii: radii, progress: 1, color: palette[1], time: time)
                    ZStack {
                        // La luz que se derrama por la pantalla, ancha y suave.
                        LitLine(screenWidth: width, notch: notch, radii: radii, progress: 1)
                            .stroke(colors.opacity(0.35),
                                    style: StrokeStyle(lineWidth: 44, lineCap: .round, lineJoin: .round))
                            .blur(radius: 26)
                            .blendMode(.plusLighter)
                        ForEach(NeonLine.layers) { layer in
                            LitLine(screenWidth: width, notch: notch, radii: radii, progress: 1)
                                .stroke(layer.white ? AnyShapeStyle(Color.white.opacity(layer.opacity))
                                                    : AnyShapeStyle(colors.opacity(layer.opacity)),
                                        style: StrokeStyle(lineWidth: layer.width, lineCap: .round, lineJoin: .round))
                                .blur(radius: layer.blur)
                                .blendMode(.plusLighter)
                        }
                    }
                    // En la GPU: pintados por CPU, estos trazos con degradado y desenfoque ocupaban la mitad
                    // del hilo principal y entrecortaban todo lo demás (por ejemplo, arrastrar una tarjeta).
                    .drawingGroup()
                    .opacity(pulse)
                }
            }
        }
        .compositingGroup()
        // Mientras trabaja, la luz va un poco más baja; si te necesita, a todo su brillo.
        .opacity(glow.pulses ? 1 : Self.workingBrightness)
        .frame(width: width, height: notch.height + 90, alignment: .top)
        .animation(resize, value: notch)
        .animation(resize, value: radii)
    }

    /// Qué tanto brilla la luz del agente trabajando (1 = como antes).
    private static let workingBrightness: Double = 0.78

    /// El borde de arriba de la pantalla y, en el medio, el contorno del notch: baja por un costado
    /// (con la curva de la oreja), sigue el borde de abajo (con sus esquinas redondeadas) y vuelve a
    /// subir. Va 1,5 pt por fuera del notch, para que la línea no quede tapada por él. Las esquinas son las
    /// del notch cerrado, salvo que se pasen otras (la tarjeta del límite, el notch abierto).
    static func outline(width: CGFloat, notch: CGSize,
                        radii: GlowRadii = GlowRadii(NotchGeometry.closedRadii)) -> Path {
        let gap: CGFloat = 1.5
        let top: CGFloat = 1.5
        let ear = radii.top
        let radius = radii.bottom + gap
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
    /// Lo que la franja de colores sobresale del notch, sumando los dos lados.
    static let bandMargin: CGFloat = 360

    /// Cuánto tardan los colores en recorrer una vuelta.
    static let period: TimeInterval = 6

    /// Cada cuánto se redibuja la luz que fluye y su humo. Se mueven muy despacio, y repintarlas en
    /// cada fotograma (hasta 120 por segundo) llenaba el hilo principal: con el tendedero, arrastrar
    /// una tarjeta iba a pocos fps.
    static let frameInterval: TimeInterval = 1.0 / 30

    /// El degradado en una franja centrada en el notch (fuera de ella, el color del borde) y que se
    /// desliza hacia la derecha. Mide dos vueltas de la paleta, así la franja siempre queda cubierta.
    /// El primer y el último color de `palette` son iguales, para que se repita sin cortes.
    static func gradient(_ palette: [Color], notch: CGSize, width: CGFloat, at time: TimeInterval) -> LinearGradient {
        let band = (notch.width + bandMargin) / width
        let phase = (time / period).truncatingRemainder(dividingBy: 1)
        let start = 0.5 - band / 2 - band * phase
        return LinearGradient(colors: palette + palette.dropFirst(),
                              startPoint: UnitPoint(x: start, y: 0),
                              endPoint: UnitPoint(x: start + 2 * band, y: 0))
    }

    /// Los azules de Notchly, para agentes de varios proveedores a la vez: los del volumen.
    static var teamPalette: [Color] { LevelGlowView.palette(.volume, capsOn: false, muted: false) }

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

/// El nivel de volumen, brillo o carga como una línea de neón
/// (NeonLine) con la misma forma que el borde de luz del agente (EdgeGlowView.outline): el borde de
/// arriba de la pantalla y, en el medio, el contorno del notch con sus alas. En un nivel se enciende
/// de izquierda a derecha: 0 % es el extremo izquierdo y 100 % el derecho. Una pista tenue marca el recorrido completo. Como en Glance, la luz
/// no es de un solo color: varios tonos fluyen despacio a lo largo de la línea (fríos para el volumen,
/// cálidos para el brillo, verdes para la carga) y se derraman hacia abajo por la pantalla. Al silenciar, el contorno entero aparece en rojo.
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

    private var palette: [Color] { Self.palette(kind, capsOn: capsOn, muted: muted) }

    /// El primero y el último son iguales, para que el degradado se repita sin cortes.
    static func palette(_ kind: NotchLevel.Kind, capsOn: Bool, muted: Bool) -> [Color] {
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
        // La luz del teclado no llega aquí (con light mode no se muestra); va con la del brillo.
        case .brightness, .keyboard:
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
        case .copiedText, .copiedImage, .pasted, .shiftKey:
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
            AwakeTimeline { date in
                let colors = flowingGradient(at: date.timeIntervalSinceReferenceDate)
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
private struct LevelSmokeView: View {
    let screenWidth: CGFloat
    let notch: CGSize
    /// Ya viene interpolado desde `TravelingLevelGlow`: si también se animara aquí, iría retrasado.
    let progress: Double
    let color: Color

    var body: some View {
        AwakeTimeline(minimumInterval: LightFlow.frameInterval) { date in
            SmokeCanvas(screenWidth: screenWidth, notch: notch, progress: progress, color: color,
                        time: date.timeIntervalSinceReferenceDate)
        }
    }
}

/// El humo en un instante (ver `LevelSmokeView`).
private struct SmokeCanvas: View, Animatable {
    let screenWidth: CGFloat
    var notch: CGSize
    var radii = GlowRadii(NotchGeometry.closedRadii)
    let progress: Double
    let color: Color
    let time: TimeInterval

    nonisolated var animatableData: AnimatablePair<CGSize.AnimatableData, GlowRadii.AnimatableData> {
        get { AnimatablePair(notch.animatableData, radii.animatableData) }
        set {
            notch.animatableData = newValue.first
            radii.animatableData = newValue.second
        }
    }

    var body: some View {
        let line = EdgeGlowView.outline(width: screenWidth, notch: notch, radii: radii)
        Canvas { graphics, _ in
            guard progress > 0.01 else { return }
            graphics.addFilter(.blur(radius: Smoke.blur))
            graphics.blendMode = .plusLighter
            for index in 0..<Smoke.count {
                let age = Smoke.age(index, at: time)
                let cycle = floor(age)
                guard let puff = Smoke.puff(index, cycle: cycle, phase: age - cycle, time: time,
                                            along: line, progress: progress) else { continue }
                let rect = CGRect(x: puff.center.x - puff.size / 2, y: puff.center.y - puff.size / 2,
                                  width: puff.size, height: puff.size)
                graphics.fill(Path(ellipseIn: rect), with: .color(color.opacity(puff.opacity)))
            }
        }
        .allowsHitTesting(false)
    }
}

/// Dónde está cada voluta del humo en cada momento. Lo usan `SmokeCanvas` y `AgentLightLayer`.
enum Smoke {
    static let count = 28
    static let lifetime: Double = 2.4
    static let blur: CGFloat = 3

    /// Cuántas vidas lleva la voluta: la parte entera es en cuál va, y el resto, cuánto de ella pasó.
    static func age(_ index: Int, at time: TimeInterval) -> Double { time / lifetime + random(index, 0) }

    /// Cuándo empieza una vida de la voluta.
    static func start(_ index: Int, cycle: Double) -> TimeInterval { (cycle - random(index, 0)) * lifetime }

    static func size(at phase: Double) -> CGFloat { 3 + 9 * phase }

    static func puff(_ index: Int, cycle: Double, phase: Double, time: TimeInterval, along line: Path,
                     progress: Double) -> (center: CGPoint, size: CGFloat, opacity: Double)? {
        let seed = Int(cycle) &* 31 &+ index
        // La raíz cuadrada carga las volutas hacia la punta de la luz.
        let along = progress * random(seed, 1).squareRoot()
        guard let birth = line.trimmedPath(from: 0, to: max(0.001, along)).currentPoint else { return nil }
        let sway = sin(time * 1.7 + random(seed, 2) * 2 * .pi) * 3 * phase
        let drift = (random(seed, 3) - 0.5) * 10 * phase
        let rise = (6 + 10 * random(seed, 4)) * phase
        return (CGPoint(x: birth.x + sway + drift, y: birth.y + rise), size(at: phase), sin(.pi * phase) * 0.22)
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

/// Las esquinas del contorno de luz: la oreja de arriba y la esquina de abajo, animables junto con el
/// tamaño para que la línea siga a la forma negra mientras se transforma.
struct GlowRadii: Equatable, Animatable {
    var top: CGFloat
    var bottom: CGFloat

    init(_ radii: (top: CGFloat, bottom: CGFloat)) {
        top = radii.top
        bottom = radii.bottom
    }

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(top, bottom) }
        set {
            top = newValue.first
            bottom = newValue.second
        }
    }
}

/// El tramo encendido del contorno. `progress` ya viene interpolado; el ancho del notch sí se anima
/// aquí, para que el contorno se achique o se agrande con la forma negra.
private struct LitLine: Shape {
    let screenWidth: CGFloat
    var notch: CGSize
    var radii = GlowRadii(NotchGeometry.closedRadii)
    let progress: Double

    var animatableData: AnimatablePair<CGSize.AnimatableData, GlowRadii.AnimatableData> {
        get { AnimatablePair(notch.animatableData, radii.animatableData) }
        set {
            notch.animatableData = newValue.first
            radii.animatableData = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        EdgeGlowView.outline(width: screenWidth, notch: notch, radii: radii)
            .trimmedPath(from: 0, to: max(0.001, min(1, progress)))
    }
}

