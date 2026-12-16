import AppKit
import SwiftUI

/// La luz del agente cuando el notch está quieto: la misma que dibuja `EdgeGlowView`, pero animada por
/// macOS (Core Animation) y no por Notchly.
///
/// Con el notch quieto la forma no cambia: solo se deslizan los colores y se mueve el humo. Cada trazo se
/// pinta una vez, como imagen, y sirve de molde a un degradado que se desliza detrás. Así Notchly no
/// trabaja en cada cuadro. Todo sale de la hora (igual que en `EdgeGlowView`), para que al pasar de una a
/// otra no se note.
struct AgentLightLayer: NSViewRepresentable {
    struct Config: Equatable {
        let palette: [Color]
        let pulses: Bool
        let brightness: Double
        let notch: CGSize
        let radii: GlowRadii
        let size: CGSize
    }

    let config: Config

    func makeNSView(context: Context) -> AgentLightView { AgentLightView() }

    func updateNSView(_ view: AgentLightView, context: Context) {
        view.show(config, scale: context.environment.displayScale)
    }
}

final class AgentLightView: NSView {
    private var shown: (config: AgentLightLayer.Config, scale: CGFloat)?
    private let root = CALayer()

    /// Los colores se deslizan despacio: 30 cuadros por segundo, como en `EdgeGlowView`.
    private static let frameRate = CAFrameRateRange(minimum: 24, maximum: 30, preferred: 30)

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.addSublayer(root)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) no se usa") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ config: AgentLightLayer.Config, scale: CGFloat) {
        if let shown, shown.config == config, shown.scale == scale { return }
        shown = (config, scale)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        root.sublayers?.forEach { $0.removeFromSuperlayer() }
        root.frame = CGRect(origin: .zero, size: config.size)
        root.masksToBounds = true
        root.opacity = Float(config.brightness)
        root.addSublayer(smoke(config, scale: scale))
        root.addSublayer(line(config, scale: scale))
        CATransaction.commit()
    }

    // MARK: - La línea

    private func line(_ config: AgentLightLayer.Config, scale: CGFloat) -> CALayer {
        let group = CALayer()
        group.frame = CGRect(origin: .zero, size: config.size)
        // Menos de 1 para que sus capas se sumen entre ellas, aparte del humo.
        group.opacity = 0.999

        // La luz que se derrama, ancha y suave, y los trazos del neón.
        let spill = NeonLine.Layer(id: -1, blur: 26, width: 44, white: false, opacity: 0.35)
        for stroke in [spill] + NeonLine.layers {
            guard let image = Self.image(of: stroke, config: config, scale: scale) else { continue }
            let shape = CALayer()
            shape.frame = group.bounds
            shape.contentsScale = scale
            shape.contents = image
            let lit: CALayer
            if stroke.white {
                lit = shape
            } else {
                lit = CALayer()
                lit.frame = group.bounds
                lit.addSublayer(flow(config))
                lit.mask = shape
            }
            // Se suman, como `.plusLighter`.
            lit.compositingFilter = "plusL"
            group.addSublayer(lit)
        }

        if config.pulses {
            let period = Double.pi / 2
            let steps = 24
            let pulse = CAKeyframeAnimation(keyPath: "opacity")
            pulse.values = (0...steps).map { step in
                0.999 * (0.45 + 0.55 * (sin(Double(step) / Double(steps) * 2 * .pi) + 1) / 2)
            }
            Self.loop(pulse, every: period, since: 0)
            group.add(pulse, forKey: "pulse")
        }
        return group
    }

    /// El degradado que se desliza (ver `LightFlow.gradient`): dos vueltas de la paleta y, a los lados, el
    /// color del borde. Avanza una vuelta por período.
    private func flow(_ config: AgentLightLayer.Config) -> CALayer {
        let width = config.size.width
        let band = config.notch.width + LightFlow.bandMargin
        let total = 2 * band + 2 * width
        let stops = config.palette + config.palette.dropFirst()
        let gradient = CAGradientLayer()
        gradient.colors = stops.map { NSColor($0).cgColor }
        gradient.locations = stops.indices.map { index in
            NSNumber(value: (width + 2 * band * Double(index) / Double(stops.count - 1)) / total)
        }
        gradient.startPoint = CGPoint(x: 0, y: 0.5)
        gradient.endPoint = CGPoint(x: 1, y: 0.5)
        gradient.anchorPoint = .zero
        gradient.bounds = CGRect(x: 0, y: 0, width: total, height: config.size.height)
        let start = width / 2 - band / 2 - width
        gradient.position = CGPoint(x: start, y: 0)

        let slide = CABasicAnimation(keyPath: "position.x")
        slide.fromValue = start
        slide.toValue = start - band
        Self.loop(slide, every: LightFlow.period, since: 0)
        gradient.add(slide, forKey: "flow")
        return gradient
    }

    /// Un trazo en blanco, con el mismo dibujo y desenfoque que en `EdgeGlowView`.
    ///
    /// SwiftUI suma la luz en sRGB y macOS en los colores de la pantalla (P3), que se saturan más tarde: el
    /// centro de la línea salía un poco más blanco. Por eso los trazos blancos van más bajos sobre el tubo
    /// (medido comparando las dos luces píxel por píxel).
    private static func image(of stroke: NeonLine.Layer, config: AgentLightLayer.Config, scale: CGFloat) -> CGImage? {
        let path = EdgeGlowView.outline(width: config.size.width, notch: config.notch, radii: config.radii)
        let tube = NeonLine.layers[2]
        func draw(_ layer: NeonLine.Layer, opacity: Double) -> some View {
            path.stroke(.white.opacity(opacity),
                        style: StrokeStyle(lineWidth: layer.width, lineCap: .round, lineJoin: .round))
                .blur(radius: layer.blur)
        }
        let renderer = ImageRenderer(content: ZStack {
            draw(stroke, opacity: stroke.opacity)
            if stroke.white { draw(tube, opacity: 0.25).blendMode(.destinationOut) }
        }
        .compositingGroup()
        .frame(width: config.size.width, height: config.size.height))
        renderer.scale = scale
        return renderer.cgImage
    }

    // MARK: - El humo

    private func smoke(_ config: AgentLightLayer.Config, scale: CGFloat) -> CALayer {
        let group = CALayer()
        group.frame = CGRect(origin: .zero, size: config.size)
        let line = EdgeGlowView.outline(width: config.size.width, notch: config.notch, radii: config.radii)

        // Cada voluta crece de 3 a 12 pt: un dibujo por paso, ya desenfocado.
        let steps = 12
        let side: CGFloat = 36
        let sprites = (0...steps).compactMap { step -> CGImage? in
            let size = Smoke.size(at: Double(step) / Double(steps))
            let renderer = ImageRenderer(content: Circle().fill(config.palette[1])
                .frame(width: size, height: size)
                .blur(radius: Smoke.blur)
                .frame(width: side, height: side))
            renderer.scale = scale
            return renderer.cgImage
        }
        guard sprites.count == steps + 1 else { return group }

        // Varias vidas distintas antes de repetirse. Cada una empieza y termina invisible: la vuelta no se ve.
        let lives = 8
        let now = Date().timeIntervalSinceReferenceDate
        for index in 0..<Smoke.count {
            let first = floor(Smoke.age(index, at: now))
            let start = Smoke.start(index, cycle: first)
            var times: [NSNumber] = [], positions: [CGPoint] = [], opacities: [Double] = [], contents: [CGImage] = []
            for life in 0..<lives {
                for step in 0...steps {
                    let phase = Double(step) / Double(steps)
                    let time = start + (Double(life) + phase) * Smoke.lifetime
                    let puff = Smoke.puff(index, cycle: first + Double(life), phase: phase, time: time,
                                          along: line, progress: 1)
                    times.append(NSNumber(value: (Double(life) + phase) / Double(lives)))
                    positions.append(puff?.center ?? .zero)
                    opacities.append(puff?.opacity ?? 0)
                    contents.append(sprites[step])
                }
            }
            let layer = CALayer()
            layer.bounds = CGRect(x: 0, y: 0, width: side, height: side)
            layer.contentsScale = scale
            layer.opacity = 0
            let tracks: [(String, [Any])] = [("position", positions.map { NSValue(point: $0) }),
                                             ("opacity", opacities), ("contents", contents)]
            for (key, values) in tracks {
                let animation = CAKeyframeAnimation(keyPath: key)
                animation.values = values
                animation.keyTimes = times
                Self.loop(animation, every: Smoke.lifetime * Double(lives), since: start)
                layer.add(animation, forKey: key)
            }
            group.addSublayer(layer)
        }
        return group
    }

    /// Repite la animación sin fin, en el punto que le toca según la hora: empezó en `origin`.
    private static func loop(_ animation: CAAnimation, every duration: TimeInterval, since origin: TimeInterval) {
        let elapsed = (Date().timeIntervalSinceReferenceDate - origin).truncatingRemainder(dividingBy: duration)
        animation.duration = duration
        animation.beginTime = CACurrentMediaTime() - elapsed
        animation.repeatCount = .infinity
        animation.isRemovedOnCompletion = false
        animation.preferredFrameRateRange = frameRate
    }
}
