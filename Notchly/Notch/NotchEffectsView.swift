import SwiftUI

/// Efectos de luz alrededor del notch, en una ventana transparente a pantalla completa que está
/// debajo del notch y no recibe clics (ver NotchWindowController):
/// - **Onda**: cuando un agente termina, sale del notch un anillo con su forma que se expande por la
///   pantalla y se apaga (doble, como en la referencia).
/// - **Borde de luz**: mientras un agente trabaja, una línea brillante que recorre el borde de arriba
///   de la pantalla y, al llegar al notch, baja por su costado, sigue su borde de abajo y vuelve a
///   subir. Un destello la recorre; late en amarillo si te necesita.
struct NotchEffectsView: View {
    let model: NotchViewModel

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                if let glow = model.edgeGlow {
                    EdgeGlowView(glow: glow, notch: model.bodySize, width: proxy.size.width)
                        .transition(.opacity)
                }
                ForEach(model.ripples) { ripple in
                    RippleView(ripple: ripple, start: model.bodySize, screen: proxy.size)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
        }
        .allowsHitTesting(false)
        .animation(.easeInOut(duration: 0.6), value: model.edgeGlow)
    }
}

/// Una onda: cuándo empezó y de qué color.
struct NotchRipple: Identifiable, Equatable {
    let id = UUID()
    let color: Color
    let start = Date()

    /// Sale rápido como en Glance, pero con una curva suave.
    static let duration: TimeInterval = 1.2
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
                flash(&graphics, size: size, elapsed: elapsed)
                // Un borde doble, como en Glance: la segunda línea va pegada por dentro de la primera,
                // a una distancia fija (si saliera un instante después, al principio se separarían
                // mucho y parecerían dos barridas).
                draw(&graphics, size: size, progress: elapsed / NotchRipple.duration, strength: 1, inset: 0)
                draw(&graphics, size: size, progress: elapsed / NotchRipple.duration, strength: 0.45, inset: 9)
            }
        }
    }

    /// La "explosión", como en el video de Glance: la onda sale rápido con forma de cuenco, termina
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

        // Estela, como en Glance: lo que el anillo ya recorrió queda un poco más claro, más pegado
        // al borde y casi nada cerca del notch. Solo la línea de afuera la deja.
        if inset == 0 {
            var inside = path
            inside.closeSubpath()
            var trail = graphics
            trail.clip(to: inside)
            trail.addFilter(.blur(radius: 50))
            trail.stroke(path, with: .color(ripple.color.opacity(0.5 * fade)), lineWidth: 190)
            trail.fill(inside, with: .color(ripple.color.opacity(0.1 * fade)))
        }

        var halo = graphics
        halo.addFilter(.blur(radius: 20))
        halo.stroke(path, with: .color(ripple.color.opacity(fade)), lineWidth: 30)
        var glow = graphics
        glow.addFilter(.blur(radius: 4))
        glow.stroke(path, with: .color(ripple.color.opacity(fade)), lineWidth: 7)
        graphics.stroke(path, with: .color(.white.opacity(0.9 * fade)), lineWidth: 2.2)
    }

    /// El destello del contorno del notch justo cuando sale la onda.
    private func flash(_ graphics: inout GraphicsContext, size: CGSize, elapsed: Double) {
        let progress = elapsed / 0.35
        guard progress > 0, progress < 1 else { return }
        let strength = sin(.pi * progress)
        let path = Self.uShape(centerX: size.width / 2, width: start.width + 4, height: start.height + 2,
                               radius: NotchGeometry.closedRadii.bottom + 2)
        var halo = graphics
        halo.addFilter(.blur(radius: 14))
        halo.stroke(path, with: .color(ripple.color.opacity(strength)), lineWidth: 18)
        graphics.stroke(path, with: .color(.white.opacity(0.9 * strength)), lineWidth: 2)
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

// MARK: - Borde de luz

private struct EdgeGlowView: View {
    let glow: NotchEdgeGlow
    /// El cuerpo del notch cerrado (con sus alas, si están): la línea rodea esa forma.
    let notch: CGSize
    let width: CGFloat

    /// Cuánto tarda el destello en recorrer la línea.
    private static let streakPeriod: TimeInterval = 3.2

    var body: some View {
        let line = Self.outline(width: width, notch: notch)
        TimelineView(.animation) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            let pulse = glow.pulses ? 0.45 + 0.55 * (sin(time * 4) + 1) / 2 : 1
            let phase = time.truncatingRemainder(dividingBy: Self.streakPeriod) / Self.streakPeriod
            ZStack {
                // Resplandor difuso alrededor de la línea.
                line.stroke(glow.color.opacity(0.7), style: StrokeStyle(lineWidth: 22, lineJoin: .round))
                    .blur(radius: 14)
                line.stroke(glow.color, style: StrokeStyle(lineWidth: 3, lineJoin: .round))
                    .blur(radius: 0.8)
                // El destello que la recorre (también baja y sube por el notch).
                line.trimmedPath(from: max(0, phase - 0.06), to: phase)
                    .stroke(.white.opacity(0.9), style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
                    .blur(radius: 1)
            }
            .opacity(pulse)
        }
        .frame(width: width, height: notch.height + 70, alignment: .top)
        // Más fuerte cerca del notch y más tenue hacia los costados.
        .mask {
            LinearGradient(stops: [
                .init(color: .black.opacity(0.2), location: 0),
                .init(color: .black, location: 0.3),
                .init(color: .black, location: 0.7),
                .init(color: .black.opacity(0.2), location: 1),
            ], startPoint: .leading, endPoint: .trailing)
        }
    }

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
