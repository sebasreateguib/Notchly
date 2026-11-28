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

    static let duration: TimeInterval = 1.4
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
                // Dos anillos: el segundo sale un poco después y más tenue.
                draw(&graphics, size: size, progress: elapsed / NotchRipple.duration, strength: 1)
                draw(&graphics, size: size, progress: (elapsed - 0.12) / NotchRipple.duration, strength: 0.55)
            }
        }
    }

    private func draw(_ graphics: inout GraphicsContext, size: CGSize, progress: Double, strength: Double) {
        guard progress > 0, progress < 1 else { return }
        let grow = 1 - pow(1 - progress, 3)  // sale rápido y frena
        let width = start.width + (size.width * 0.82 - start.width) * grow
        let height = start.height + (size.height * 0.5 - start.height) * grow
        let radius = min(14 + 250 * grow, height, width / 2)
        let path = Self.uShape(centerX: size.width / 2, width: width, height: height, radius: radius)

        // Entra en 0,08 s y se apaga mientras crece.
        let fade = min(1, progress / 0.06) * pow(1 - progress, 1.3) * strength
        var halo = graphics
        halo.addFilter(.blur(radius: 16))
        halo.stroke(path, with: .color(ripple.color.opacity(fade)), lineWidth: 20)
        graphics.stroke(path, with: .color(ripple.color.opacity(fade)), lineWidth: 4)
        graphics.stroke(path, with: .color(.white.opacity(0.85 * fade)), lineWidth: 1.8)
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
