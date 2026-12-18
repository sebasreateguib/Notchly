import Accelerate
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

    /// Cuántas veces por segundo avanzan los colores y el humo, todos en el mismo instante. Se mueven tan
    /// despacio que no se nota, y entre paso y paso la franja no cambia. Con animaciones continuas, macOS la
    /// volvía a componer (con todo lo que tiene detrás) en cada cuadro de la pantalla, aunque se le pidieran
    /// menos por segundo: era la mayor parte de lo que gastaba en GPU.
    private static let stepsPerSecond = 15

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

        for (image, isWhite) in Self.strokes(config, scale: scale) {
            let shape = CALayer()
            shape.frame = group.bounds
            shape.contentsScale = scale
            shape.contents = image
            let lit: CALayer
            if isWhite {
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

    /// Los trazos de la línea (la luz que se derrama, ancha y suave, y los del neón) en tres moldes. Los de
    /// color llevan el mismo degradado: sumar sus luces es lo mismo que sumar sus moldes y pintarlo una vez.
    /// Donde la suma pasa de 1 (el centro del tubo), lo que sobra va en otro: es lo que aclara el color ahí.
    private static func strokes(_ config: AgentLightLayer.Config, scale: CGFloat)
        -> [(image: CGImage, isWhite: Bool)] {
        let spill = NeonLine.Layer(id: -1, blur: 26, width: 44, white: false, opacity: 0.35)
        let width = Int((config.size.width * scale).rounded()), height = Int((config.size.height * scale).rounded())
        let count = width * height
        var color = [Float](repeating: 0, count: count), white = color
        for stroke in [spill] + NeonLine.layers {
            guard let image = image(of: stroke, config: config, scale: scale),
                  let alpha = alpha(of: image, width: width, height: height) else { return [] }
            if stroke.white { vDSP.add(white, alpha, result: &white) } else { vDSP.add(color, alpha, result: &color) }
        }
        return [(color, false), (vDSP.add(-1, color), false), (white, true)].compactMap { alpha, isWhite in
            mask(alpha, width: width, height: height).map { ($0, isWhite) }
        }
    }

    /// La opacidad de cada píxel, de 0 a 1.
    private static func alpha(of image: CGImage, width: Int, height: Int) -> [Float]? {
        var bytes = [UInt8](repeating: 0, count: width * height)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? vDSP.divide(vDSP.integerToFloatingPoint(bytes, floatingPointType: Float.self), 255) : nil
    }

    /// Una imagen blanca con esa opacidad (lo que se sale de 0 a 1 se recorta).
    private static func mask(_ alpha: [Float], width: Int, height: Int) -> CGImage? {
        let level = vDSP.floatingPointToInteger(vDSP.multiply(255, vDSP.clip(alpha, to: 0...1)),
                                                integerType: UInt8.self, rounding: .towardNearestInteger)
        // Blanco premultiplicado: los cuatro canales valen lo mismo.
        var pixels = Data(count: level.count * 4)
        let packed = level.withUnsafeBytes { source in
            pixels.withUnsafeMutableBytes { out in
                var plane = vImage_Buffer(data: UnsafeMutableRawPointer(mutating: source.baseAddress),
                                          height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: width)
                var result = vImage_Buffer(data: out.baseAddress, height: vImagePixelCount(height),
                                           width: vImagePixelCount(width), rowBytes: width * 4)
                return vImageConvert_Planar8toARGB8888(&plane, &plane, &plane, &plane, &result, vImage_Flags(kvImageNoFlags))
            }
        }
        guard packed == kvImageNoError, let data = CGDataProvider(data: pixels as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: data, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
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

        let count = Int(LightFlow.period) * Self.stepsPerSecond
        gradient.add(Self.stepped("position.x", (0..<count).map { start - band * Double($0) / Double(count) },
                                  every: LightFlow.period), forKey: "flow")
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
            var positions: [CGPoint] = [], opacities: [Double] = [], contents: [CGImage] = []
            for life in 0..<lives {
                for step in 0...steps {
                    let phase = Double(step) / Double(steps)
                    let time = start + (Double(life) + phase) * Smoke.lifetime
                    let puff = Smoke.puff(index, cycle: first + Double(life), phase: phase, time: time,
                                          along: line, progress: 1)
                    positions.append(puff?.center ?? .zero)
                    opacities.append(puff?.opacity ?? 0)
                    contents.append(sprites[step])
                }
            }
            let layer = CALayer()
            layer.bounds = CGRect(x: 0, y: 0, width: side, height: side)
            layer.contentsScale = scale
            layer.opacity = 0
            // Esos puntos, leídos en los pasos del reloj común: si cada voluta cambiara cuando le toca, la
            // franja se volvería a componer por cada una.
            let period = Smoke.lifetime * Double(lives)
            let count = Int((period * Double(Self.stepsPerSecond)).rounded())
            var stepPositions: [NSValue] = [], stepOpacities: [Double] = [], stepContents: [CGImage] = []
            for tick in 0..<count {
                let turns = (Double(tick) / Double(Self.stepsPerSecond) - start) / period
                let place = (turns - floor(turns)) * Double(lives)
                let life = min(lives - 1, Int(place))
                let key = (place - Double(life)) * Double(steps)
                let step = min(steps - 1, Int(key))
                let mix = key - Double(step)
                let a = life * (steps + 1) + step, b = a + 1
                stepPositions.append(NSValue(point: CGPoint(x: positions[a].x + (positions[b].x - positions[a].x) * mix,
                                                            y: positions[a].y + (positions[b].y - positions[a].y) * mix)))
                stepOpacities.append(opacities[a] + (opacities[b] - opacities[a]) * mix)
                stepContents.append(contents[mix < 0.5 ? a : b])
            }
            let tracks: [(String, [Any])] = [("position", stepPositions), ("opacity", stepOpacities),
                                             ("contents", stepContents)]
            for (key, values) in tracks {
                layer.add(Self.stepped(key, values, every: period), forKey: key)
            }
            group.addSublayer(layer)
        }
        return group
    }

    /// Una animación que avanza a saltos, todas en los mismos instantes: entre salto y salto no cambia nada y
    /// macOS no tiene que volver a componer la franja.
    private static func stepped(_ key: String, _ values: [Any], every duration: TimeInterval) -> CAAnimation {
        let animation = CAKeyframeAnimation(keyPath: key)
        animation.values = values
        animation.keyTimes = (0...values.count).map { NSNumber(value: Double($0) / Double(values.count)) }
        animation.calculationMode = .discrete
        loop(animation, every: duration, since: 0)
        return animation
    }

    /// Repite la animación sin fin, en el punto que le toca según la hora: empezó en `origin`.
    private static func loop(_ animation: CAAnimation, every duration: TimeInterval, since origin: TimeInterval) {
        let elapsed = (Date().timeIntervalSinceReferenceDate - origin).truncatingRemainder(dividingBy: duration)
        animation.duration = duration
        animation.beginTime = CACurrentMediaTime() - elapsed
        animation.repeatCount = .infinity
        animation.isRemovedOnCompletion = false
    }
}
