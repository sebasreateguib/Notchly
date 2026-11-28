import SwiftUI

/// El personaje de Claude Code dibujado a mano por partes (cuerpo, ojos, brazos y patas), para
/// animar cada una por separado, como hace el CLI con sus poses. A diferencia de la terminal, que
/// salta de pose en pose, aquí se pasa de una a otra suavemente, a la frecuencia de la pantalla.
///
/// Las medidas salen de `assets/claude.svg` (una grilla de 24 × 24): cuerpo de 18 × 12, ojos de
/// 1,5 × 2,85 recortados en el cuerpo, un brazo de 3 a cada lado y cuatro patas de 1,5 × 2,9.
///
/// | Estado | Animación |
/// |---|---|
/// | Esperando | parpadea cada tanto |
/// | Pensando | mira a un lado y al otro, y parpadea |
/// | Leyendo | los ojos recorren de izquierda a derecha, como leyendo una línea |
/// | Editando | camina de un lado al otro del ala, moviendo las patas y mirando hacia donde va |
/// | Ejecutando | camina en el lugar alternando las patas y moviendo los brazos |
/// | Te necesita | levanta un brazo y saluda, con un "!" amarillo |
/// | Terminado | se da vuelta y levanta los dos brazos, con un ✓ verde |
/// | Error | ojos en X y tiembla, con una ✕ roja |
struct ClaudeCritter: View {
    let state: AgentState
    var size: CGFloat = 20

    static let bodyColor = Color(red: 215 / 255, green: 119 / 255, blue: 87 / 255)

    /// Cuándo empezó el estado actual (algunas animaciones pasan una sola vez al entrar).
    @State private var stateStart = Date()
    /// El estado anterior: durante `blendDuration` se mezclan las dos poses, así nada salta.
    @State private var previous: (state: AgentState, start: Date)?
    private static let blendDuration = 0.3
    /// Lugar extra alrededor del icono para dibujar (fracción del tamaño, por lado).
    private static let margin: CGFloat = 0.4

    var body: some View {
        TimelineView(.animation) { context in
            let now = context.date
            // El lienzo es más grande que el icono, para que al caminar o levantar los brazos no
            // se corte; ocupa en la pantalla solo `size`.
            Canvas { graphics, _ in
                graphics.translateBy(x: size * Self.margin, y: size * Self.margin)
                Self.draw(pose(at: now), in: &graphics, side: size)
            }
            .frame(width: size * (1 + 2 * Self.margin), height: size * (1 + 2 * Self.margin))
            .frame(width: size, height: size)
            .overlay(alignment: .topTrailing) { AgentStateBadge(state: state, size: size) }
        }
        .onChange(of: state) { oldState, _ in
            previous = (oldState, stateStart)
            stateStart = Date()
        }
    }

    // MARK: - Poses

    /// Todo lo que se puede mover, en unidades de la grilla de 24.
    struct Pose {
        var x: CGFloat = 0
        /// Inclinación en grados, apoyado en las patas.
        var tilt: Double = 0
        /// Vuelta sobre el eje vertical, en grados (0 de frente, 180 de espaldas).
        var turn: Double = 0
        var eyeX: CGFloat = 0
        /// 1 abiertos, 0 cerrados.
        var eyeOpen: CGFloat = 1
        /// Ojos en X (0 normales, 1 en X).
        var xEyes: CGFloat = 0
        /// Cuánto sube cada pata (de izquierda a derecha).
        var legLift: [CGFloat] = [0, 0, 0, 0]
        /// Brazos: 0 a los costados, 1 levantados.
        var armLeft: Double = 0
        var armRight: Double = 0
        /// Saludo: el brazo levantado se inclina hacia afuera, en grados.
        var wave: Double = 0

        static func mix(_ a: Pose, _ b: Pose, _ t: CGFloat) -> Pose {
            func m(_ x: CGFloat, _ y: CGFloat) -> CGFloat { x + (y - x) * t }
            func m(_ x: Double, _ y: Double) -> Double { x + (y - x) * Double(t) }
            return Pose(x: m(a.x, b.x), tilt: m(a.tilt, b.tilt), turn: m(a.turn, b.turn),
                        eyeX: m(a.eyeX, b.eyeX), eyeOpen: m(a.eyeOpen, b.eyeOpen), xEyes: m(a.xEyes, b.xEyes),
                        legLift: zip(a.legLift, b.legLift).map { m($0, $1) },
                        armLeft: m(a.armLeft, b.armLeft), armRight: m(a.armRight, b.armRight),
                        wave: m(a.wave, b.wave))
        }
    }

    private func pose(at now: Date) -> Pose {
        let current = Self.pose(for: state, time: now.timeIntervalSinceReferenceDate,
                                elapsed: now.timeIntervalSince(stateStart))
        guard let previous else { return current }
        let progress = now.timeIntervalSince(stateStart) / Self.blendDuration
        guard progress < 1 else { return current }
        let old = Self.pose(for: previous.state, time: now.timeIntervalSinceReferenceDate,
                            elapsed: now.timeIntervalSince(previous.start))
        return Pose.mix(old, current, CGFloat(Self.ease(progress)))
    }

    private static func pose(for state: AgentState, time: TimeInterval, elapsed: TimeInterval) -> Pose {
        var pose = Pose()
        switch state {
        case .idle:
            pose.eyeOpen = blink(time, every: 4)

        case .thinking:
            // Mira a la izquierda, al centro, a la derecha y vuelve, con pausas.
            let phase = time.truncatingRemainder(dividingBy: 4) / 4
            let keys: [(Double, Double)] = [(0, 0), (0.12, -1.6), (0.38, -1.6), (0.5, 0), (0.62, 1.6), (0.88, 1.6), (1, 0)]
            pose.eyeX = CGFloat(keyframes(keys, phase))
            pose.eyeOpen = blink(time, every: 3.3)

        case .reading:
            // Recorre la línea despacio y vuelve rápido al principio.
            let phase = time.truncatingRemainder(dividingBy: 1.8) / 1.8
            let keys: [(Double, Double)] = [(0, -1.8), (0.75, 1.8), (1, -1.8)]
            pose.eyeX = CGFloat(keyframes(keys, phase))
            pose.eyeOpen = blink(time, every: 5)

        case .editing:
            // Va y vuelve por el ala en 2,4 s, con cuatro pasos por vuelta.
            let cycle = time.truncatingRemainder(dividingBy: 2.4) / 2.4
            pose.x = -cos(cycle * 2 * .pi) * 5.3
            let velocity = sin(cycle * 2 * .pi)  // > 0: va a la derecha
            pose.eyeX = CGFloat(velocity) * 1.4
            pose.tilt = sin(cycle * 8 * .pi) * 4
            pose.legLift = walkingLegs(cycle * 4)

        case .running:
            // Camina en el lugar.
            let cycle = time.truncatingRemainder(dividingBy: 0.5) / 0.5
            pose.legLift = walkingLegs(cycle)
            pose.tilt = sin(cycle * 2 * .pi) * 3
            pose.armLeft = 0.3 * max(0, sin(cycle * 2 * .pi))
            pose.armRight = 0.3 * max(0, -sin(cycle * 2 * .pi))
            pose.eyeOpen = blink(time, every: 4.5)

        case .waiting:
            // Levanta el brazo izquierdo y saluda (el "!" va arriba a la derecha).
            pose.armLeft = 1
            pose.wave = 6 + sin(time * 9) * 12
            pose.eyeX = -0.8
            pose.eyeOpen = blink(time, every: 3)

        case .done:
            // Al entrar: una vuelta completa con los brazos arriba; después, quieto y contento.
            let spin = min(1, elapsed / 0.9)
            pose.turn = ease(spin) * 360
            let arms = elapsed < 0.15 ? elapsed / 0.15 : elapsed < 1.5 ? 1 : max(0, 1 - (elapsed - 1.5) / 0.3)
            pose.armLeft = arms
            pose.armRight = arms
            pose.eyeOpen = blink(time, every: 4)

        case .error:
            pose.xEyes = 1
            // Tiembla en ráfagas de medio segundo cada 2 s.
            let phase = time.truncatingRemainder(dividingBy: 2)
            if phase < 0.5 { pose.x = sin(phase * 50) * 0.9 * (1 - phase / 0.5) }
        }
        return pose
    }

    /// Patas al caminar: las de afuera y las de adentro se alternan. `cycle`: 0 a 1 por paso doble.
    private static func walkingLegs(_ cycle: Double) -> [CGFloat] {
        let wave = sin(cycle.truncatingRemainder(dividingBy: 1) * 2 * .pi)
        let a = CGFloat(max(0, wave)) * 1.3
        let b = CGFloat(max(0, -wave)) * 1.3
        return [a, b, a, b]
    }

    /// Parpadeo de 0,16 s cada `every` segundos.
    private static func blink(_ time: TimeInterval, every period: Double) -> CGFloat {
        let phase = time.truncatingRemainder(dividingBy: period)
        guard phase < 0.16 else { return 1 }
        return CGFloat(abs(phase / 0.08 - 1))
    }

    /// Interpola entre puntos (fase, valor) con curva suave.
    private static func keyframes(_ keys: [(Double, Double)], _ phase: Double) -> Double {
        for index in 1..<keys.count where phase <= keys[index].0 {
            let (t0, v0) = keys[index - 1]
            let (t1, v1) = keys[index]
            return v0 + (v1 - v0) * ease((phase - t0) / (t1 - t0))
        }
        return keys.last?.1 ?? 0
    }

    private static func ease(_ t: Double) -> Double {
        let t = min(max(t, 0), 1)
        return t < 0.5 ? 2 * t * t : 1 - pow(-2 * t + 2, 2) / 2
    }

    // MARK: - Dibujo

    private static func draw(_ pose: Pose, in graphics: inout GraphicsContext, side: CGFloat) {
        let unit = side / 24
        var g = graphics
        g.scaleBy(x: unit, y: unit)
        // Inclinación y vuelta, alrededor de la base (donde apoyan las patas).
        let pivot = CGPoint(x: 12 + pose.x, y: 20)
        let turn = pose.turn * .pi / 180
        let facing = cos(turn)
        g.translateBy(x: pivot.x, y: pivot.y)
        g.rotate(by: .degrees(pose.tilt))
        g.scaleBy(x: max(abs(facing), 0.06), y: 1)
        g.translateBy(x: -12, y: -20)

        let color = GraphicsContext.Shading.color(bodyColor)
        // De perfil o de espaldas no se ven los ojos; al girar se corren hacia el lado que mira.
        let showsFace = facing > 0.15
        let eyeX = min(max(pose.eyeX + CGFloat(sin(turn)) * 2.2, -2.6), 2.6)

        // Cuerpo con los ojos recortados.
        var body = Path(CGRect(x: 3, y: 5, width: 18, height: 12.08))
        let eyeHeight = 2.85 * pose.eyeOpen
        let eyeY = 8.1 + (2.85 - eyeHeight) / 2
        let cutEyes = showsFace && pose.xEyes < 0.5 && eyeHeight > 0.05
        if cutEyes {
            body.addRect(CGRect(x: 6 + eyeX, y: eyeY, width: 1.49, height: eyeHeight))
            body.addRect(CGRect(x: 16.51 + eyeX, y: eyeY, width: 1.49, height: eyeHeight))
        }
        g.fill(body, with: color, style: FillStyle(eoFill: true))

        // Ojos en X.
        if showsFace, pose.xEyes >= 0.5 {
            for centerX in [6.75 + eyeX, 17.25 + eyeX] {
                var cross = Path()
                cross.move(to: CGPoint(x: centerX - 1, y: 8.5))
                cross.addLine(to: CGPoint(x: centerX + 1, y: 10.5))
                cross.move(to: CGPoint(x: centerX + 1, y: 8.5))
                cross.addLine(to: CGPoint(x: centerX - 1, y: 10.5))
                g.stroke(cross, with: .color(.black), style: StrokeStyle(lineWidth: 0.75, lineCap: .round))
            }
        }

        // Brazos: a los costados son un bloque de 3 × 3,1; al levantarse se afinan y se estiran hacia
        // arriba pegados al cuerpo, hasta pasar un poco la cabeza. El saludo los inclina hacia afuera.
        for side in [-1.0, 1.0] {
            let raise = CGFloat(side < 0 ? pose.armLeft : pose.armRight)
            let width = 3 - 1.3 * raise
            let top = 10.95 - 7.2 * raise
            let bottom = 14.05 - 3 * raise
            let shoulderX: CGFloat = side < 0 ? 3 : 21
            var arm = g
            arm.translateBy(x: shoulderX, y: bottom)
            arm.rotate(by: .degrees(side * -pose.wave * Double(raise)))
            let x = side < 0 ? -width : 0
            arm.fill(Path(CGRect(x: x, y: top - bottom, width: width, height: bottom - top)), with: color)
        }

        // Patas: al levantarse se acortan desde abajo, el cuerpo no se mueve.
        for (index, legX) in [4.487, 7.488, 15.0, 18.0].enumerated() {
            let lift = pose.legLift[index]
            g.fill(Path(CGRect(x: legX, y: 17.06, width: 1.513, height: max(0.4, 2.94 - lift))), with: color)
        }
    }
}

/// El "!", el ✓ o la ✕ al lado del icono del agente, según el estado.
struct AgentStateBadge: View {
    let state: AgentState
    let size: CGFloat

    var body: some View {
        switch state {
        case .waiting:
            Text("!")
                .font(.system(size: size * 0.55, weight: .black, design: .rounded))
                .foregroundStyle(.yellow)
                .offset(x: size * 0.3, y: -size * 0.25)
        case .done, .error:
            Image(systemName: state == .done ? "checkmark.circle.fill" : "xmark.circle.fill")
                .font(.system(size: size * 0.45))
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, state.tint)
                .offset(x: size * 0.25, y: size * 0.55)
        default:
            EmptyView()
        }
    }
}
