import SwiftUI

/// Lo que muestra la píldora de la pantalla bloqueada: el volumen o el brillo, y en qué fase está.
@MainActor
@Observable
final class LockScreenLevelModel {
    enum Kind { case volume, brightness }

    var kind = Kind.volume
    /// 0 a 1.
    var value: Float = 0
    var isMuted = false
    var isShown = false
    /// Fase «presionando»: gorda, con el icono y el borde abultado. Al soltar queda la barra delgada.
    var isExpanded = false
    /// La estás arrastrando o tienes el mouse encima: no se esconde.
    var isDragging = false
    var isHovering = false

    var isInteracting: Bool { isDragging || isHovering }
}

/// La animación de volumen de iOS 18 sobre la pantalla bloqueada (la del «pop-out bezel»), en el borde
/// izquierdo. Medida en un video de referencia (referencias/videos):
/// 1. Al cambiar el valor, la píldora aparece gorda y crece desde abajo en ~0.15 s, con su icono, y
///    el borde negro de la pantalla se abulta un poco hacia adentro, a su altura.
/// 2. Al dejar de cambiarlo, se adelgaza a una barra fina (~1/4 del ancho), sin icono, y el borde se
///    recoge. Un momento después se va.
/// También se arrastra con el mouse.
struct LockScreenLevelPill: View {
    let model: LockScreenLevelModel
    /// Arrastraste hasta este valor (0 a 1).
    let onSet: (Float) -> Void
    /// Tocaste la píldora: que no se esconda todavía.
    let onTouch: () -> Void
    @AppStorage(NotchSettings.lockScreenGlassKey) private var glassLook = NotchSettings.lockScreenGlassDefault

    /// La píldora gorda (presionando) y el ancho de la barra delgada.
    static let size = CGSize(width: 40, height: 168)
    static let thinWidth: CGFloat = 9
    /// Distancia de la píldora al borde de la pantalla.
    static let edgeInset: CGFloat = 14

    /// El borde abultado: cuánto sobresale, su alto total y cuánto miden las curvas que lo unen al borde.
    static let bulgeWidth: CGFloat = 9
    static let bulgeTransition: CGFloat = 46
    static let bulgeHeight: CGFloat = size.height + 2 * 22
    /// Cuánto se sale la ventana por la izquierda de la pantalla: el borde abultado nace fuera, así que
    /// al hincharse nunca deja un hueco.
    static let overhang: CGFloat = 12
    static let panelSize = CGSize(width: overhang + edgeInset + size.width + 28, height: bulgeHeight + 24)

    private static let iconSize: CGFloat = 15

    var body: some View {
        let level = CGFloat(model.kind == .volume && model.isMuted ? 0 : model.value)

        ZStack(alignment: .leading) {
            bulge
            pill(level)
                .padding(.leading, Self.overhang + Self.edgeInset)
        }
        .frame(width: Self.panelSize.width, height: Self.panelSize.height, alignment: .leading)
    }

    /// El borde negro de la pantalla que se abulta hacia adentro mientras presionas.
    private var bulge: some View {
        let shown = model.isShown && model.isExpanded
        return LockScreenBulgeShape(overhang: Self.overhang, transition: Self.bulgeTransition)
            .fill(.black)
            .frame(width: Self.overhang + Self.bulgeWidth, height: Self.bulgeHeight)
            .scaleEffect(x: shown ? 1 : 0.01, y: shown ? 1 : 0.7, anchor: .leading)
            .opacity(shown ? 1 : 0)
            .animation(.spring(response: 0.34, dampingFraction: 0.7), value: shown)
    }

    private func pill(_ level: CGFloat) -> some View {
        let width = model.isExpanded ? Self.size.width : Self.thinWidth
        return ZStack(alignment: .leading) {
            ZStack {
                LockScreenGlass(cornerRadius: width / 2,
                                look: LockScreenGlass.Look(rawValue: glassLook) ?? .liquid)
                // Un poco de oscuro debajo del relleno, para que la parte vacía se lea sobre fondos claros.
                Capsule().fill(.black.opacity(0.18))
                fill(level)
            }
            .frame(width: width, height: Self.size.height)
            .clipShape(Capsule())
            .shadow(color: .black.opacity(0.3), radius: 8)
            // Crece desde abajo y de lado, como en el video, mientras aparece.
            .scaleEffect(x: model.isShown ? 1 : 0.5, y: model.isShown ? 1 : 0.2, anchor: .bottomLeading)
            .opacity(model.isShown ? 1 : 0)
            .animation(.spring(response: 0.3, dampingFraction: 0.82), value: model.isShown)
            .animation(.spring(response: 0.34, dampingFraction: 0.78), value: model.isExpanded)
        }
        // Se toca en el ancho de la gorda aunque esté delgada: así siempre se puede agarrar.
        .frame(width: Self.size.width, height: Self.size.height, alignment: .leading)
        .contentShape(Capsule())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    model.isDragging = true
                    let value = 1 - drag.location.y / Self.size.height
                    let clamped = Float(min(1, max(0, value)))
                    model.value = clamped
                    onSet(clamped)
                    onTouch()
                }
                .onEnded { _ in
                    model.isDragging = false
                    onTouch()
                }
        )
        .onHover { hovering in
            model.isHovering = hovering
            if hovering { onTouch() }
        }
        .environment(\.colorScheme, .dark)
    }

    /// El relleno blanco y el icono: gris sobre lo vacío y oscuro cuando el relleno ya lo cubre.
    private func fill(_ level: CGFloat) -> some View {
        ZStack(alignment: .bottom) {
            icon(.white.opacity(0.9))
            Rectangle().fill(.white.opacity(0.95))
                .frame(height: Self.size.height * level)
                .overlay(alignment: .bottom) {
                    icon(.black.opacity(0.75))
                        .frame(height: Self.size.height, alignment: .bottom)
                        .frame(height: Self.size.height * level, alignment: .bottom)
                        .clipped()
                }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .animation(model.isDragging ? nil : .spring(response: 0.28, dampingFraction: 0.85), value: level)
    }

    @ViewBuilder
    private func icon(_ color: Color) -> some View {
        Group {
            switch model.kind {
            case .volume:
                if model.isMuted || model.value <= 0.001 {
                    Image(systemName: "speaker.slash.fill")
                } else {
                    Image(systemName: "speaker.wave.3.fill", variableValue: Double(model.value))
                }
            case .brightness:
                Image(systemName: "sun.max.fill")
            }
        }
        .font(.system(size: Self.iconSize, weight: .semibold))
        .foregroundStyle(color)
        .frame(width: Self.size.width, height: Self.size.width)
        // Solo en la fase gorda: la barra delgada no lleva icono.
        .opacity(model.isExpanded ? 1 : 0)
        .animation(.easeOut(duration: 0.15), value: model.isExpanded)
    }
}

/// El borde izquierdo de la pantalla abultado hacia adentro: sale del borde con una curva suave (tangente
/// a él), sigue recto y vuelve con otra igual. La parte de `overhang` queda fuera de la pantalla.
struct LockScreenBulgeShape: Shape {
    let overhang: CGFloat
    let transition: CGFloat

    func path(in rect: CGRect) -> Path {
        let edge = rect.minX + overhang
        let t = min(transition, rect.height / 2)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: edge, y: rect.minY))
        path.addCurve(to: CGPoint(x: rect.maxX, y: rect.minY + t),
                      control1: CGPoint(x: edge, y: rect.minY + t * 0.55),
                      control2: CGPoint(x: rect.maxX, y: rect.minY + t * 0.45))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - t))
        path.addCurve(to: CGPoint(x: edge, y: rect.maxY),
                      control1: CGPoint(x: rect.maxX, y: rect.maxY - t * 0.45),
                      control2: CGPoint(x: edge, y: rect.maxY - t * 0.55))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
