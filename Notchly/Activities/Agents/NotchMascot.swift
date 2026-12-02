import AppKit
import SwiftUI

/// La mascota de Notchly: la cara del icono de la app, sin el bloque oscuro de fondo. Una loma azul
/// brillante, con el borde de arriba inclinado y dos ojos alargados. Sale en el ala izquierda del notch
/// cuando hay agentes de varios proveedores a la vez (ver `NotchPeekView`); con uno solo, se ve el icono
/// de ese proveedor.
///
/// Se dibuja en un solo `Canvas`, en la grilla de 1024 × 1024 de `assets/notchly-icon.svg`, para que
/// sea idéntica al icono y escale sin perder nada.
///
/// | Estado | Cómo se ve |
/// |---|---|
/// | Reposo | respira despacio y parpadea cada tanto |
/// | Trabajando | mira a todos lados, parpadea, rebota y un brillo recorre el borde. Leyendo, los ojos van de izquierda a derecha como por renglones; pensando, miran arriba |
/// | Te necesita | ojos grandes y saltitos |
/// | Terminado | ojos felices (arcos) |
/// | Error | ojos en X y tiembla |
struct NotchMascot: View {
    let state: AgentState
    var size: CGFloat = 20

    /// Para que dos mascotas no parpadeen ni miren a la vez.
    @State private var seed = Double.random(in: 0..<40)

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
            let time = context.date.timeIntervalSinceReferenceDate + seed
            Canvas { graphics, canvas in
                // La cara ocupa `box` de la grilla: se centra y deja margen para el brillo del borde y los saltos.
                let scale = min(canvas.width / Self.box.width, canvas.height / Self.box.height) * 0.84
                var layer = graphics
                layer.translateBy(x: canvas.width / 2, y: canvas.height / 2)
                layer.scaleBy(x: scale, y: scale)
                layer.translateBy(x: -Self.box.midX, y: -Self.box.midY)
                Self.draw(&layer, state: state, time: time)
            }
            .frame(width: size, height: size)
        }
        .accessibilityHidden(true)
    }

    // MARK: - Dibujo

    /// Lo que ocupa la cara en la grilla del icono, del punto más alto del borde a la base.
    private static let box = CGRect(x: 80, y: 318, width: 876, height: 612)

    private static let blueHigh = Color(red: 0.663, green: 0.8, blue: 1)
    private static let blueMid = Color(red: 0.31, green: 0.533, blue: 1)
    private static let blueLow = Color(red: 0.165, green: 0.322, blue: 0.831)

    /// Su azul, el del centro del cuerpo. La luz del borde parte de él, igual que las demás luces parten del
    /// color de su agente (ver `LightFlow.tones`).
    static let blue = blueMid
    private static let eyeColor = Color(red: 0.039, green: 0.071, blue: 0.149)

    /// El borde de arriba: inclinado como la curva del icono, más alto a la derecha.
    private static let rim: Path = {
        var path = Path()
        path.move(to: CGPoint(x: 130, y: 520))
        path.addCurve(to: CGPoint(x: 900, y: 360), control1: CGPoint(x: 300, y: 330), control2: CGPoint(x: 760, y: 270))
        return path
    }()

    /// El cuerpo: el azul del icono, pero redondo por todos lados (en el icono los lados son rectos porque
    /// los corta el cuadrado; sin el fondo se verían cortados). Los lados se abomban y la base es curva.
    private static let body: Path = {
        var path = rim
        path.addCurve(to: CGPoint(x: 880, y: 860), control1: CGPoint(x: 990, y: 418), control2: CGPoint(x: 960, y: 760))
        path.addCurve(to: CGPoint(x: 160, y: 880), control1: CGPoint(x: 800, y: 960), control2: CGPoint(x: 260, y: 940))
        path.addCurve(to: CGPoint(x: 130, y: 520), control1: CGPoint(x: 60, y: 820), control2: CGPoint(x: 60, y: 600))
        path.closeSubpath()
        return path
    }()

    /// Los ojos del icono: el centro de cada uno (el derecho, más arriba) y su tamaño.
    private static let eyeCenters = [CGPoint(x: 393.2, y: 622.9), CGPoint(x: 638.8, y: 599.2)]
    private static let eyeSize = CGSize(width: 118.8, height: 245.6)
    private static let eyeTilt = Angle.degrees(-14)

    private static func draw(_ graphics: inout GraphicsContext, state: AgentState, time: TimeInterval) {
        // Cada estado mueve todo el cuerpo: saltos, temblor, rebote o la respiración del reposo.
        var shakeX = 0.0, lift = 0.0, squash = 0.0
        switch state {
        case .waiting:
            lift = -40 * abs(sin(time * 5))
        case .error:
            shakeX = 16 * sin(time * 42)
        case let working where working.isWorking:
            // Un rebote corto: al tocar el piso se aplasta un poco.
            let bounce = abs(sin(time * 3.4))
            lift = -22 * bounce
            squash = 0.035 * (1 - bounce) - 0.012
        default:
            squash = 0.012 * sin(time * 1.6)
        }
        // Se aplasta desde la base, no desde el centro.
        let base = box.maxY
        graphics.translateBy(x: shakeX, y: lift + base)
        graphics.scaleBy(x: 1 + squash * 0.6, y: 1 - squash)
        graphics.translateBy(x: 0, y: -base)

        let top = CGPoint(x: 0, y: 235), bottom = CGPoint(x: 0, y: 924)
        graphics.fill(body, with: .linearGradient(
            Gradient(stops: [.init(color: blueHigh, location: 0), .init(color: blueMid, location: 0.45),
                             .init(color: blueLow, location: 1)]), startPoint: top, endPoint: bottom))
        let shade = Color(red: 0.039, green: 0.102, blue: 0.4)
        graphics.fill(body, with: .linearGradient(
            Gradient(stops: [.init(color: shade.opacity(0), location: 0.55), .init(color: shade.opacity(0.45), location: 1)]),
            startPoint: top, endPoint: bottom))
        graphics.fill(body, with: .radialGradient(
            Gradient(colors: [.white.opacity(0.55), .white.opacity(0)]),
            center: CGPoint(x: 347, y: 359), startRadius: 0, endRadius: 480))

        var glow = graphics
        glow.addFilter(.blur(radius: 12))
        glow.stroke(rim, with: .color(.white.opacity(0.85)), style: StrokeStyle(lineWidth: 16, lineCap: .round))
        graphics.stroke(rim, with: .color(.white.opacity(0.9)), style: StrokeStyle(lineWidth: 9, lineCap: .round))

        // Trabajando, un brillo recorre el borde de izquierda a derecha.
        if state.isWorking {
            let phase = (time / 1.6).truncatingRemainder(dividingBy: 1) * 1.4 - 0.2
            let spark = rim.trimmedPath(from: max(0, phase - 0.12), to: min(1, max(0, phase)))
            var sparkGlow = graphics
            sparkGlow.addFilter(.blur(radius: 14))
            sparkGlow.stroke(spark, with: .color(.white), style: StrokeStyle(lineWidth: 30, lineCap: .round))
            graphics.stroke(spark, with: .color(.white), style: StrokeStyle(lineWidth: 12, lineCap: .round))
        }

        drawEyes(&graphics, state: state, time: time)
    }

    private static func drawEyes(_ graphics: inout GraphicsContext, state: AgentState, time: TimeInterval) {
        var w = eyeSize.width, h = eyeSize.height
        var look = CGPoint.zero
        switch state {
        case .waiting:
            w *= 1.12
            h *= 1.15
        case .idle:
            h *= blink(at: time, every: 4.2)
        case .reading:
            look = readingGaze(at: time)
            h *= 0.82 * blink(at: time, every: 3.4)
        case .thinking:
            // Mira hacia arriba, de un lado al otro, como buscando la idea.
            look = CGPoint(x: 46 * sin(time * 0.9), y: -38 + 10 * sin(time * 1.7))
            h *= blink(at: time, every: 3.1)
        case let working where working.isWorking:
            look = dartingGaze(at: time)
            h *= blink(at: time, every: 2.8)
        default: break
        }

        for center in eyeCenters {
            var eye = graphics
            eye.translateBy(x: center.x + look.x, y: center.y + look.y)
            eye.rotate(by: eyeTilt)

            switch state {
            case .done:
                var arc = Path()
                arc.move(to: CGPoint(x: -64, y: 24))
                arc.addQuadCurve(to: CGPoint(x: 64, y: 24), control: CGPoint(x: 0, y: -80))
                eye.stroke(arc, with: .color(eyeColor), style: StrokeStyle(lineWidth: 46, lineCap: .round))
            case .error:
                var cross = Path()
                cross.move(to: CGPoint(x: -52, y: -52)); cross.addLine(to: CGPoint(x: 52, y: 52))
                cross.move(to: CGPoint(x: 52, y: -52)); cross.addLine(to: CGPoint(x: -52, y: 52))
                eye.stroke(cross, with: .color(eyeColor), style: StrokeStyle(lineWidth: 42, lineCap: .round))
            default:
                let rect = CGRect(x: -w / 2, y: -h / 2, width: w, height: h)
                eye.fill(Path(roundedRect: rect, cornerRadius: min(w, h) / 2), with: .color(eyeColor))
                // El brillo del icono, abajo del ojo; se va con el parpadeo.
                if h > w * 1.2 {
                    let shine = CGRect(x: -19, y: h * 0.12, width: 38, height: h * 0.26)
                    eye.fill(Path(roundedRect: shine, cornerRadius: 19), with: .color(.white.opacity(0.12)))
                }
            }
        }
    }

    /// Cuánto de alto tienen los ojos: 1 abiertos y casi cerrados un instante cada `every` segundos.
    private static func blink(at time: TimeInterval, every period: Double) -> Double {
        let phase = (time / period).truncatingRemainder(dividingBy: 1)
        guard phase > 0.94 else { return 1 }
        return 1 - 0.9 * sin(.pi * (phase - 0.94) / 0.06)
    }

    /// Leyendo: los ojos van despacio de izquierda a derecha y vuelven rápido al principio del renglón
    /// siguiente, un poco más abajo.
    private static func readingGaze(at time: TimeInterval) -> CGPoint {
        let line = time / 1.3
        let phase = line.truncatingRemainder(dividingBy: 1)
        let x = phase < 0.82 ? -40 + 80 * (phase / 0.82) : 40 - 80 * ((phase - 0.82) / 0.18)
        let row = Int(line) % 3
        return CGPoint(x: x, y: Double(row) * 12 - 6)
    }

    /// Trabajando: cada poco mira a otro lado, con un salto rápido de los ojos, y se queda ahí.
    private static func dartingGaze(at time: TimeInterval) -> CGPoint {
        let period = 0.9
        let step = (time / period).rounded(.down)
        let phase = time / period - step
        let from = gazeTarget(step - 1), to = gazeTarget(step)
        let t = min(1, phase / 0.18)
        let ease = t * t * (3 - 2 * t)
        return CGPoint(x: from.x + (to.x - from.x) * ease, y: from.y + (to.y - from.y) * ease)
    }

    /// Un punto a dónde mirar, distinto en cada paso pero siempre el mismo para el mismo paso.
    private static func gazeTarget(_ step: Double) -> CGPoint {
        func noise(_ n: Double) -> Double {
            let value = sin(n * 12.9898) * 43758.5453
            return value - value.rounded(.down)
        }
        return CGPoint(x: (noise(step) * 2 - 1) * 48, y: (noise(step + 71.3) * 2 - 1) * 26)
    }
}

// MARK: - Barra de menú

extension NotchMascot {
    /// El icono de la barra de menú: la silueta de la cara con los ojos recortados. Es una imagen
    /// plantilla, así que macOS la pinta en blanco o negro según la barra, como los demás iconos.
    static let menuBarIcon: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            // La cara, a todo el ancho y centrada de alto.
            let scale = min(rect.width / box.width, rect.height / box.height)
            context.translateBy(x: (rect.width - box.width * scale) / 2, y: (rect.height - box.height * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -box.minX, y: -box.minY)
            context.addPath(body.cgPath)
            context.fillPath()
            // Los ojos, recortados, un poco más gruesos para que se lean a 18 pt.
            context.setBlendMode(.clear)
            for center in eyeCenters {
                context.saveGState()
                context.translateBy(x: center.x, y: center.y)
                context.rotate(by: CGFloat(eyeTilt.radians))
                let width = eyeSize.width * 1.15, height = eyeSize.height * 1.05
                context.addPath(CGPath(roundedRect: CGRect(x: -width / 2, y: -height / 2, width: width, height: height),
                                       cornerWidth: width / 2, cornerHeight: width / 2, transform: nil))
                context.fillPath()
                context.restoreGState()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Notchly"
        return image
    }()
}
