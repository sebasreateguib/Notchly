import SwiftUI

/// Forma del notch: las esquinas de arriba se abren hacia afuera (para fundirse con la barra de menú)
/// y las de abajo son redondeadas. Los dos radios son animables, y eso da el efecto "líquido".
///
/// Misma técnica que DynamicNotchKit (Kai Azim, MIT) y boring.notch (GPL-3.0).
/// El `rect` incluye las "orejas" de arriba: el cuerpo mide `rect.width - 2 * topCornerRadius`.
struct NotchShape: Shape {
    var topCornerRadius: CGFloat
    var bottomCornerRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topCornerRadius, bottomCornerRadius) }
        set {
            topCornerRadius = newValue.first
            bottomCornerRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let top = topCornerRadius
        let bottom = min(bottomCornerRadius, (rect.width - 2 * top) / 2, rect.height - top)
        let left = rect.minX + top
        let right = rect.maxX - top

        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        // Oreja izquierda: curva hacia adentro y hacia abajo.
        path.addQuadCurve(to: CGPoint(x: left, y: rect.minY + top),
                          control: CGPoint(x: left, y: rect.minY))
        path.addLine(to: CGPoint(x: left, y: rect.maxY - bottom))
        path.addQuadCurve(to: CGPoint(x: left + bottom, y: rect.maxY),
                          control: CGPoint(x: left, y: rect.maxY))
        path.addLine(to: CGPoint(x: right - bottom, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: right, y: rect.maxY - bottom),
                          control: CGPoint(x: right, y: rect.maxY))
        path.addLine(to: CGPoint(x: right, y: rect.minY + top))
        // Oreja derecha.
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY),
                          control: CGPoint(x: right, y: rect.minY))
        path.closeSubpath()
        return path
    }
}

#Preview {
    NotchShape(topCornerRadius: 6, bottomCornerRadius: 14)
        .fill(.black)
        .frame(width: 200, height: 32)
        .padding()
        .background(.white)
}
