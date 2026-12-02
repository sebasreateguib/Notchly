import AppKit
import SwiftUI

// Los avisos de un instante con light mode (Caps Lock, copiar, pegar, Shift y silencio): el notch se
// ensancha un poco y la luz le recorre el contorno, cada aviso a su manera.

/// La luz que recorre el contorno del notch. Queda siempre montada (en pausa) para seguir la forma
/// mientras se ensancha, desde el primer cuadro.
/// - **Caps Lock**: dos destellos de todo el contorno, uno al aparecer y otro ya ancho.
/// - **Copiar**: un destello va de izquierda a derecha y vuelve. **Pegar**: al revés.
/// - **Shift**: nace en el centro del borde de abajo y se parte en dos hacia las esquinas.
/// - **Silencio**: la luz del borde de abajo se enciende y se recoge al centro hasta apagarse.
/// - **Canción nueva** (`trackTint`): un destello del color del álbum cruza el contorno de izquierda a
///   derecha, desde el ala donde aparece la carátula, y todo el contorno se enciende un momento.
/// - **Bienvenida** (`isWelcome`): un destello da una vuelta entera al contorno de la tarjeta mientras
///   crece, y deja un filo de luz mientras se queda.
struct NoticeGlowView: View, Animatable {
    /// El aviso a la vista; `nil` si no hay.
    let level: NotchLevel?
    var notch: CGSize
    let width: CGFloat
    let start: Date
    /// La bienvenida al abrir la app, en vez de un aviso.
    var isWelcome = false
    /// Los radios de la forma (arriba y abajo): la tarjeta de bienvenida los tiene más grandes.
    var ear = NotchGeometry.closedRadii.top
    var corner = NotchGeometry.closedRadii.bottom
    /// El color del álbum de la canción nueva, en vez de un aviso.
    var trackTint: Color?
    /// La tarjeta del límite de uso de un agente, en vez de un aviso.
    var usage: UsageLimitNotice?

    /// Cuando ya no queda luz: la de un aviso es corta; la de la bienvenida dura lo que la tarjeta.
    private static let noticeLength: TimeInterval = 1.2
    private static let welcomeLength: TimeInterval = 4.4
    private static let trackLength: TimeInterval = 1.4
    /// Lo que se queda la tarjeta del límite (`NotchAnimation.usageCardHold`).
    private static let usageLength: TimeInterval = 6.5
    private var length: TimeInterval {
        isWelcome ? Self.welcomeLength : usage != nil ? Self.usageLength
            : trackTint != nil ? Self.trackLength : Self.noticeLength
    }
    @State private var isLit = false

    nonisolated var animatableData: AnimatablePair<CGSize.AnimatableData, AnimatablePair<CGFloat, CGFloat>> {
        get { .init(notch.animatableData, .init(ear, corner)) }
        set {
            notch.animatableData = newValue.first
            ear = newValue.second.first
            corner = newValue.second.second
        }
    }

    var body: some View {
        TimelineView(.animation(paused: !isLit)) { context in
            let elapsed = context.date.timeIntervalSince(start)
            Canvas { graphics, _ in
                guard isLit, level != nil || isWelcome || trackTint != nil || usage != nil,
                      elapsed >= 0, elapsed < length else { return }
                var light = graphics
                light.blendMode = .plusLighter
                draw(&light, level: level, at: elapsed)
            }
        }
        .frame(width: width, height: notch.height + 60, alignment: .top)
        .allowsHitTesting(false)
        .task(id: start) {
            let left = length - Date().timeIntervalSince(start)
            guard left > 0 else { return }
            isLit = true
            try? await Task.sleep(for: .seconds(left))
            if !Task.isCancelled { isLit = false }
        }
    }

    // MARK: - Cada aviso

    private func draw(_ graphics: inout GraphicsContext, level: NotchLevel?, at t: TimeInterval) {
        if isWelcome {
            drawWelcome(&graphics, at: t)
            return
        }
        if let usage {
            drawUsage(&graphics, usage, at: t)
            return
        }
        if let trackTint {
            drawTrack(&graphics, color: trackTint, at: t)
            return
        }
        guard let level else { return }
        let outline = Outline(width: width, notch: notch, ear: ear, cornerRadius: corner)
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
            // La luz del borde de abajo se enciende y se recoge hacia el centro hasta apagarse: el
            // sonido que se va. Con los mismos tonos que los demás avisos.
            let reach = track([(0.03, 0.24), (0.2, 0.22), (0.55, 0.11), (0.9, 0.015)])
            let strength = track([(0, 0), (0.05, 1), (0.4, 0.8), (0.9, 0)])
            let bottom = outline.path.trimmedPath(from: 0.5 - reach, to: 0.5 + reach)
            stroke(&graphics, bottom, outline, width: 16, blur: 9, color: Tones.blue.halo, opacity: 0.6 * strength)
            stroke(&graphics, bottom, outline, width: 7, blur: 3, color: Tones.blue.mid, opacity: 0.75 * strength)
            stroke(&graphics, bottom, outline, width: 2.8, blur: 0.6, color: .white, opacity: strength)

        case .brightness, .keyboard, .charge, .lowBattery, .lowPower:
            break
        }
    }

    /// Canción nueva: un destello del color del álbum va de izquierda a derecha por el contorno (nace del
    /// lado de la carátula) y todo el contorno se enciende de golpe y se apaga suave, para que se note
    /// aunque el destello vaya lejos.
    private func drawTrack(_ graphics: inout GraphicsContext, color: Color, at t: TimeInterval) {
        let outline = Outline(width: width, notch: notch, ear: ear, cornerRadius: corner)
        let tones = Tones.album(color)
        let position = Self.value([(0.02, 0), (0.1, 0.07), (0.75, 0.94), (1.0, 1)], at: t)
        let strength = Self.value([(0, 0), (0.06, 1), (0.85, 1), (1.2, 0)], at: t)
        comet(&graphics, outline, at: position, length: 120, strength: strength, tones: tones)

        let rim = Self.value([(0, 0), (0.07, 0.9), (0.5, 0.4), (1.3, 0)], at: t)
        let path = outline.path
        stroke(&graphics, path, outline, width: 17, blur: 9, color: tones.halo, opacity: 0.65 * rim)
        stroke(&graphics, path, outline, width: 6, blur: 2.5, color: tones.mid, opacity: 0.75 * rim)
        stroke(&graphics, path, outline, width: 2.2, blur: 0.6, color: .white, opacity: 0.8 * rim)
    }

    /// La bienvenida: un destello da la vuelta al contorno de izquierda a derecha (la forma todavía está
    /// creciendo, y el contorno la sigue) y, al terminar, todo el contorno se enciende y se queda en un
    /// filo tenue hasta que la tarjeta se recoge.
    private func drawWelcome(_ graphics: inout GraphicsContext, at t: TimeInterval) {
        let outline = Outline(width: width, notch: notch, ear: ear, cornerRadius: corner)
        let position = Self.value([(0.12, 0), (1.4, 1)], at: t)
        let strength = Self.value([(0, 0), (0.15, 1), (1.3, 1), (1.5, 0)], at: t)
        comet(&graphics, outline, at: position, length: 120, strength: strength, tones: .blue)

        let rim = Self.value([(1.25, 0), (1.45, 0.95), (2.2, 0.3), (3.9, 0.3), (4.3, 0)], at: t)
        let path = outline.path
        stroke(&graphics, path, outline, width: 17, blur: 9, color: Tones.blue.halo, opacity: 0.7 * rim)
        stroke(&graphics, path, outline, width: 7, blur: 3, color: Tones.blue.mid, opacity: 0.85 * rim)
        stroke(&graphics, path, outline, width: 2.4, blur: 0.6, color: .white, opacity: rim)
    }

    /// El límite de uso, en el color del agente que avisa:
    /// - **80 % y 90 %**: un destello da la vuelta a la tarjeta mientras crece, como la bienvenida.
    /// - **Agotado**: todo el contorno destella dos veces, como una alarma.
    /// - **De vuelta** (se reinició después de agotarse): el destello que da la vuelta, como el 80 %.
    /// Después el filo se queda encendido y late despacio mientras la tarjeta se lee.
    private func drawUsage(_ graphics: inout GraphicsContext, _ usage: UsageLimitNotice, at t: TimeInterval) {
        let outline = Outline(width: width, notch: notch, ear: ear, cornerRadius: corner)
        // Del color del agente que avisa (naranja Claude, azul Codex); lo grave lo dice el destello.
        let tones = Tones.album(usage.agent.color)
        // Hasta dónde llega la entrada; desde ahí el filo late sin saltos (empieza en `rest`).
        let settle: Double = usage.isExhausted ? 1.1 : 2.2
        let rest = 0.45
        let rim: Double
        if t < settle {
            if usage.isExhausted {
                rim = Self.value([(0, 0), (0.06, 1), (0.2, 0.55), (0.3, 0.1), (0.38, 0.1), (0.46, 1),
                                  (0.7, 0.6), (settle, rest)], at: t)
            } else {
                let position = Self.value([(0.12, 0), (1.4, 1)], at: t)
                let strength = Self.value([(0, 0), (0.15, 1), (1.3, 1), (1.5, 0)], at: t)
                comet(&graphics, outline, at: position, length: 120, strength: strength, tones: tones)
                rim = Self.value([(1.25, 0), (1.45, 0.95), (settle, rest)], at: t)
            }
        } else {
            // Late cada 1,8 s y se apaga al final, junto con la tarjeta.
            let breath = rest - 0.12 + 0.12 * cos((t - settle) * 2 * .pi / 1.8)
            let fade = Self.value([(Self.usageLength - 0.7, 1), (Self.usageLength - 0.1, 0)], at: t)
            rim = breath * fade
        }
        let path = outline.path
        stroke(&graphics, path, outline, width: 17, blur: 9, color: tones.halo, opacity: 0.7 * rim)
        stroke(&graphics, path, outline, width: 7, blur: 3, color: tones.mid, opacity: 0.85 * rim)
        stroke(&graphics, path, outline, width: 2.4, blur: 0.6, color: .white, opacity: rim)
    }

    private struct Tones {
        let halo: Color
        let mid: Color
        let core: Color

        static let blue = Tones(halo: Color(red: 0.22, green: 0.5, blue: 1),
                                mid: Color(red: 0.55, green: 0.9, blue: 1), core: .white)
        /// El color del álbum es apagado (para leerse sobre negro): como luz se sube a un tono vivo, con un
        /// centro más claro. Un álbum casi gris da una luz blanca.
        static func album(_ color: Color) -> Tones {
            let rgb = NSColor(color).usingColorSpace(.sRGB) ?? .white
            var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
            rgb.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
            let vivid = saturation < 0.06 ? 0 : min(1, max(0.6, saturation * 2.2))
            return Tones(halo: Color(hue: hue, saturation: vivid, brightness: 1),
                         mid: Color(hue: hue, saturation: vivid * 0.45, brightness: 1), core: .white)
        }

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

        init(width: CGFloat, notch: CGSize, ear top: CGFloat, cornerRadius: CGFloat) {
            let gap: CGFloat = 1
            // Con la forma todavía chica, un radio grande no puede pasar de la mitad de su lado.
            let corner = min(cornerRadius, notch.height / 2, notch.width / 2)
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
