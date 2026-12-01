import SwiftUI

// Los avisos de un instante con light mode (Caps Lock, copiar, pegar, Shift y silencio): el notch se
// ensancha un poco y la luz le recorre el contorno, cada aviso a su manera.

/// La luz que recorre el contorno del notch. Queda siempre montada (en pausa) para seguir la forma
/// mientras se ensancha, desde el primer cuadro.
/// - **Caps Lock**: dos destellos de todo el contorno, uno al aparecer y otro ya ancho.
/// - **Copiar**: un destello va de izquierda a derecha y vuelve. **Pegar**: al revés.
/// - **Shift**: nace en el centro del borde de abajo y se parte en dos hacia las esquinas.
/// - **Silencio**: apenas una línea tenue en el borde de abajo.
struct NoticeGlowView: View, Animatable {
    /// El aviso a la vista; `nil` si no hay.
    let level: NotchLevel?
    var notch: CGSize
    let width: CGFloat
    let start: Date

    /// Cuando ya no queda luz de ningún aviso.
    private static let length: TimeInterval = 1.2
    @State private var isLit = false

    nonisolated var animatableData: CGSize.AnimatableData {
        get { notch.animatableData }
        set { notch.animatableData = newValue }
    }

    var body: some View {
        TimelineView(.animation(paused: !isLit)) { context in
            let elapsed = context.date.timeIntervalSince(start)
            Canvas { graphics, _ in
                guard isLit, let level, elapsed >= 0, elapsed < Self.length else { return }
                var light = graphics
                light.blendMode = .plusLighter
                draw(&light, level: level, at: elapsed)
            }
        }
        .frame(width: width, height: notch.height + 60, alignment: .top)
        .allowsHitTesting(false)
        .task(id: start) {
            let left = Self.length - Date().timeIntervalSince(start)
            guard left > 0 else { return }
            isLit = true
            try? await Task.sleep(for: .seconds(left))
            if !Task.isCancelled { isLit = false }
        }
    }

    // MARK: - Cada aviso

    private func draw(_ graphics: inout GraphicsContext, level: NotchLevel, at t: TimeInterval) {
        let outline = Outline(width: width, notch: notch)
        func track(_ keys: [(Double, Double)]) -> Double { Self.value(keys, at: t) }

        switch level.kind {
        case .copiedText, .copiedImage, .pasted:
            var position = track([(0.02, 0), (0.12, 0.13), (0.4, 0.88), (0.5, 0.96), (0.6, 0.88), (0.92, 0.14), (1.08, 0)])
            if level.kind == .pasted { position = 1 - position }
            let strength = track([(0, 0), (0.06, 1), (0.92, 1), (1.12, 0)])
            comet(&graphics, outline, at: position, length: 88, strength: strength, tones: .blue)

        case .shiftKey:
            let apart = track([(0.03, 0), (0.12, 0.03), (0.3, 0.2), (0.46, 0.32), (0.66, 0.42)])
            let strength = track([(0, 0), (0.05, 1), (0.46, 1), (0.7, 0)])
            // Juntos al principio se ven como uno solo.
            for side in apart < 0.001 ? [0.0] : [-1.0, 1.0] {
                comet(&graphics, outline, at: 0.5 + side * apart, length: 50, strength: strength, tones: .warm)
            }

        case .capsLock:
            let flashes: [(Double, Double)] = level.value > 0
                ? [(0, 0), (0.04, 0.9), (0.12, 0.65), (0.19, 0), (0.22, 0), (0.31, 1), (0.39, 0.85), (0.56, 0)]
                : [(0, 0), (0.05, 0.7), (0.4, 0)]
            let strength = track(flashes)
            let path = outline.path
            stroke(&graphics, path, outline, width: 17, blur: 9, color: Tones.blue.halo, opacity: 0.7 * strength)
            stroke(&graphics, path, outline, width: 7, blur: 3, color: Tones.blue.mid, opacity: 0.85 * strength)
            stroke(&graphics, path, outline, width: 3, blur: 0.6, color: .white, opacity: strength)

        case .volume:
            let strength = track([(0, 0), (0.04, 0.85), (0.2, 0.4), (0.5, 0)])
            let bottom = outline.path.trimmedPath(from: 0.22, to: 0.78)
            stroke(&graphics, bottom, outline, width: 6, blur: 4, color: Color(red: 0.75, green: 0.6, blue: 1),
                   opacity: 0.45 * strength)
            stroke(&graphics, bottom, outline, width: 2.2, blur: 0.8, color: .white, opacity: 0.6 * strength)

        case .brightness, .keyboard, .charge, .lowBattery, .lowPower:
            break
        }
    }

    private struct Tones {
        let halo: Color
        let mid: Color
        let core: Color

        static let blue = Tones(halo: Color(red: 0.22, green: 0.5, blue: 1),
                                mid: Color(red: 0.55, green: 0.9, blue: 1), core: .white)
        static let warm = Tones(halo: Color(red: 0.4, green: 0.65, blue: 1),
                                mid: Color(red: 0.85, green: 0.96, blue: 1), core: Color(red: 1, green: 0.97, blue: 0.9))
    }

    /// Un destello sobre el contorno: grueso en el medio y fino en las puntas, con su halo.
    private func comet(_ graphics: inout GraphicsContext, _ outline: Outline, at position: Double, length: CGFloat,
                       strength: Double, tones: Tones) {
        guard strength > 0.001 else { return }
        let half = Double(length / 2 / outline.length)
        func piece(_ scale: Double) -> Path {
            let from = max(0, position - half * scale), to = min(1, position + half * scale)
            return outline.path.trimmedPath(from: from, to: max(from + 0.001, to))
        }
        stroke(&graphics, piece(1.1), outline, width: 22, blur: 10, color: tones.halo, opacity: 0.7 * strength)
        stroke(&graphics, piece(1), outline, width: 11, blur: 4, color: tones.mid, opacity: 0.8 * strength)
        // Muchos tramos cada vez más cortos y gruesos: así el grosor cambia sin escalones.
        for step in 0..<9 {
            let part = Double(step) / 8
            stroke(&graphics, piece(0.96 - 0.74 * part), outline, width: 2 + 5.5 * part, blur: 1.5,
                   color: tones.core, opacity: strength * 0.9)
        }
    }

    private func stroke(_ graphics: inout GraphicsContext, _ path: Path, _ outline: Outline, width: CGFloat,
                        blur: CGFloat, color: Color, opacity: Double) {
        guard opacity > 0.001 else { return }
        var g = graphics
        g.addFilter(.blur(radius: blur))
        g.stroke(path, with: outline.fading(color.opacity(opacity)),
                 style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }

    /// El borde de arriba de la pantalla a cada lado y el contorno del notch (como `NotchShape`), de
    /// izquierda a derecha. La mitad del recorrido es el centro del borde de abajo.
    private struct Outline {
        let path: Path
        /// Largo aproximado, para medir los destellos en puntos.
        let length: CGFloat
        private let ends: (CGFloat, CGFloat)

        /// Cuánto se extiende la luz sobre el borde de la pantalla.
        private static let reach: CGFloat = 70

        init(width: CGFloat, notch: CGSize) {
            let gap: CGFloat = 1
            let top = NotchGeometry.closedRadii.top
            let corner = NotchGeometry.closedRadii.bottom
            let left = width / 2 - notch.width / 2 - gap
            let right = width / 2 + notch.width / 2 + gap
            let bottom = notch.height + gap
            let start = left - top - Self.reach
            let end = right + top + Self.reach

            var path = Path()
            path.move(to: CGPoint(x: start, y: gap))
            path.addLine(to: CGPoint(x: left - top, y: gap))
            path.addQuadCurve(to: CGPoint(x: left, y: top + gap), control: CGPoint(x: left, y: gap))
            path.addLine(to: CGPoint(x: left, y: bottom - corner))
            path.addQuadCurve(to: CGPoint(x: left + corner, y: bottom), control: CGPoint(x: left, y: bottom))
            path.addLine(to: CGPoint(x: right - corner, y: bottom))
            path.addQuadCurve(to: CGPoint(x: right, y: bottom - corner), control: CGPoint(x: right, y: bottom))
            path.addLine(to: CGPoint(x: right, y: top + gap))
            path.addQuadCurve(to: CGPoint(x: right + top, y: gap), control: CGPoint(x: right, y: gap))
            path.addLine(to: CGPoint(x: end, y: gap))
            self.path = path
            let side = max(0, bottom - corner - top - gap)
            // Cada curva mide cerca de 1,62 veces su radio.
            length = 2 * (Self.reach + side + 1.62 * (top + corner)) + max(0, right - left - 2 * corner)
            ends = (start, end)
        }

        /// El color, desvanecido en las puntas del borde de la pantalla.
        func fading(_ color: Color) -> GraphicsContext.Shading {
            let (start, end) = ends
            let fade = Double(Self.reach * 0.8 / max(1, end - start))
            return .linearGradient(Gradient(stops: [
                .init(color: color.opacity(0), location: 0), .init(color: color, location: fade),
                .init(color: color, location: 1 - fade), .init(color: color.opacity(0), location: 1),
            ]), startPoint: CGPoint(x: start, y: 0), endPoint: CGPoint(x: end, y: 0))
        }
    }

    /// Valor entre puntos (segundo, valor), con curva suave.
    private static func value(_ keys: [(Double, Double)], at t: Double) -> Double {
        guard let first = keys.first, t > first.0 else { return keys.first?.1 ?? 0 }
        for index in 1..<keys.count where t <= keys[index].0 {
            let (t0, v0) = keys[index - 1]
            let (t1, v1) = keys[index]
            let x = (t - t0) / (t1 - t0)
            return v0 + (v1 - v0) * x * x * (3 - 2 * x)
        }
        return keys.last?.1 ?? 0
    }
}
