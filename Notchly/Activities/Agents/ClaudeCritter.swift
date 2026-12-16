import SwiftUI

/// El personaje de Claude Code dibujado a mano por partes (cuerpo, ojos, brazos y patas), para
/// animar cada una por separado, como hace el CLI con sus poses. A diferencia de la terminal, que
/// salta de pose en pose, aquí se pasa de una a otra suavemente, a 60 cuadros por segundo.
///
/// Las medidas salen de `assets/claude.svg` (una grilla de 24 × 24): cuerpo de 18 × 12, ojos de
/// 1,5 × 2,85 recortados en el cuerpo, un brazo de 3 a cada lado y cuatro patas de 1,5 × 2,9.
/// Cada parte es además un bloque con profundidad (`Block`): de frente no se nota, y al girar se ven
/// sus costados, en vez de aplastarse como un papel.
///
/// | Estado | Animación |
/// |---|---|
/// | Esperando | parpadea cada tanto |
/// | Pensando | mira a un lado y al otro, y parpadea |
/// | Leyendo | los ojos recorren de izquierda a derecha, como leyendo una línea |
/// | Editando | camina de un lado al otro del ala, moviendo las patas y mirando hacia donde va |
/// | Ejecutando | camina en el lugar alternando las patas y moviendo los brazos |
/// | Te necesita | levanta un brazo y saluda, con un "!" amarillo |
/// | Terminado | celebra (vuelta, saltos o salto con giro), con un ✓ verde |
/// | Error | ojos en X y tiembla, con una ✕ roja |
///
/// Además hace gestos sueltos cada tanto, y un salto al recibir una tarea (ver `ClaudeGesture`).
struct ClaudeCritter: View {
    let state: AgentState
    var size: CGFloat = 20

    static let bodyColor = Color(red: 215 / 255, green: 119 / 255, blue: 87 / 255)

    /// Cuándo empezó el estado actual (algunas animaciones pasan una sola vez al entrar).
    @State private var stateStart = Date()
    /// El estado anterior: durante `blendDuration` se mezclan las dos poses, así nada salta.
    @State private var previous: (state: AgentState, start: Date, before: AgentState?)?
    /// Para que cada personaje haga sus gestos a su ritmo.
    @State private var seed = Int.random(in: 0..<10_000)
    private static let blendDuration = 0.3
    /// A 120 (lo que da la pantalla) gasta más y en un dibujo de este tamaño no se nota.
    private static let fps: Double = 60
    /// Lugar extra alrededor del icono para dibujar (fracción del tamaño, por lado).
    private static let margin: CGFloat = 0.4

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / Self.fps)) { context in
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
            previous = (oldState, stateStart, previous?.state)
            stateStart = Date()
        }
    }

    // MARK: - Poses

    /// Todo lo que se puede mover, en unidades de la grilla de 24.
    struct Pose {
        var x: CGFloat = 0
        /// Altura: negativo en el aire, positivo hundiéndose bajo el piso (lo de abajo no se ve).
        var y: CGFloat = 0
        /// Cuánto se agacha: el cuerpo baja y las patas se acortan.
        var crouch: CGFloat = 0
        /// Inclinación en grados, apoyado en las patas.
        var tilt: Double = 0
        /// Vuelta sobre el eje vertical, en grados (0 de frente, 180 de espaldas).
        var turn: Double = 0
        var eyeX: CGFloat = 0
        /// 1 abiertos, 0 cerrados.
        var eyeOpen: CGFloat = 1
        /// Ojos en X (0 normales, 1 en X).
        var xEyes: CGFloat = 0
        /// Guiño del ojo derecho (0 a 1).
        var wink: CGFloat = 0
        /// Polvo al caer: 0 nada, hasta 1 abriéndose y desvaneciéndose.
        var puff: Double = 0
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
            return Pose(x: m(a.x, b.x), y: m(a.y, b.y), crouch: m(a.crouch, b.crouch),
                        tilt: m(a.tilt, b.tilt), turn: m(a.turn, b.turn),
                        eyeX: m(a.eyeX, b.eyeX), eyeOpen: m(a.eyeOpen, b.eyeOpen), xEyes: m(a.xEyes, b.xEyes),
                        wink: m(a.wink, b.wink), puff: b.puff,
                        legLift: zip(a.legLift, b.legLift).map { m($0, $1) },
                        armLeft: m(a.armLeft, b.armLeft), armRight: m(a.armRight, b.armRight),
                        wave: m(a.wave, b.wave))
        }
    }

    private func pose(at now: Date) -> Pose {
        let current = pose(of: state, since: stateStart, after: previous?.state, at: now)
        guard let previous else { return current }
        let progress = now.timeIntervalSince(stateStart) / Self.blendDuration
        guard progress < 1 else { return current }
        let old = pose(of: previous.state, since: previous.start, after: previous.before, at: now)
        // El giro va por el camino corto: de 360° (terminado) a 0° no hay que desandar la vuelta.
        // Se toma el ángulo que tenía al cambiar de estado, así el camino no cambia de lado a la mitad.
        let turned = pose(of: previous.state, since: previous.start, after: previous.before, at: stateStart).turn
        var from = old
        from.turn = current.turn + (turned - current.turn).remainder(dividingBy: 360)
        return Pose.mix(from, current, CGFloat(Self.ease(progress)))
    }

    /// La pose de un estado con el gesto que le toque. `after`: el estado del que venía.
    private func pose(of state: AgentState, since start: Date, after: AgentState?, at now: Date) -> Pose {
        let time = now.timeIntervalSinceReferenceDate
        let elapsed = now.timeIntervalSince(start)
        var pose = Self.pose(for: state, time: time, elapsed: elapsed)
        // Al entrar: celebra que terminó, o salta porque le llegó una tarea.
        let entrance: ClaudeGesture? = switch state {
        case .done: .celebration(seed: seed &+ Int(start.timeIntervalSinceReferenceDate))
        case .thinking where after == .idle || after == .done || after == .error: .jump
        default: nil
        }
        if let entrance, elapsed < entrance.duration {
            entrance.apply(to: &pose, at: elapsed)
        } else if let (gesture, since) = ClaudeGesture.routine(for: state, time: time, seed: seed),
                  // Solo gestos que empezaron en este estado, y después de la entrada.
                  elapsed - since > (entrance?.duration ?? 0) {
            gesture.apply(to: &pose, at: since)
        }
        return pose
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
            // La celebración al entrar es un gesto; después, quieto y contento.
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
    nonisolated static func keyframes(_ keys: [(Double, Double)], _ phase: Double) -> Double {
        for index in 1..<keys.count where phase <= keys[index].0 {
            let (t0, v0) = keys[index - 1]
            let (t1, v1) = keys[index]
            return v0 + (v1 - v0) * ease((phase - t0) / (t1 - t0))
        }
        return keys.last?.1 ?? 0
    }

    nonisolated static func ease(_ t: Double) -> Double {
        let t = min(max(t, 0), 1)
        return t < 0.5 ? 2 * t * t : 1 - pow(-2 * t + 2, 2) / 2
    }

    // MARK: - Dibujo

    /// Profundidad de cada parte, en unidades de la grilla.
    private static let bodyDepth: CGFloat = 11
    private static let legDepth: CGFloat = 1.513
    private static let armDepth: CGFloat = 3
    /// Patas de adelante y de atrás alternadas (de izquierda a derecha): de perfil se ven dos separadas.
    private static let legZ: [CGFloat] = [3.8, -3.8, -3.8, 3.8]

    /// Un bloque visto de frente (`rect`, en la grilla) con su profundidad. `z` es su centro: positivo
    /// hacia ti.
    private struct Block {
        var rect: CGRect
        var z: CGFloat = 0
        var depth: CGFloat
    }

    /// El giro sobre el eje vertical que pasa por el centro del personaje, sin perspectiva.
    private struct Turn {
        let cos: CGFloat
        let sin: CGFloat

        init(degrees: Double) {
            cos = CGFloat(Foundation.cos(degrees * .pi / 180))
            sin = CGFloat(Foundation.sin(degrees * .pi / 180))
        }

        /// Dónde se ve el punto (`x`, `z`).
        func x(_ x: CGFloat, _ z: CGFloat) -> CGFloat { 12 + (x - 12) * cos + z * sin }
        /// Qué tan cerca de ti queda.
        func depth(_ x: CGFloat, _ z: CGFloat) -> CGFloat { z * cos - (x - 12) * sin }

        /// El tramo horizontal entre dos puntos ya girados.
        func span(_ a: (CGFloat, CGFloat), _ b: (CGFloat, CGFloat), y: CGFloat, height: CGFloat) -> CGRect {
            let first = x(a.0, a.1), second = x(b.0, b.1)
            return CGRect(x: min(first, second), y: y, width: abs(second - first), height: height)
        }
    }

    /// El naranja con menos luz (1: tal cual).
    private static func shade(_ light: CGFloat) -> GraphicsContext.Shading {
        .color(Color(red: 215 / 255 * light, green: 119 / 255 * light, blue: 87 / 255 * light))
    }

    /// Un bloque girado: el costado que asoma (más oscuro) y encima la cara de adelante o la de atrás.
    /// `sideGlow` aclara el costado.
    private static func fill(_ block: Block, _ turn: Turn, in g: GraphicsContext, sideGlow: CGFloat = 0) {
        let rect = block.rect
        let front = block.z + block.depth / 2
        let back = block.z - block.depth / 2
        let faceZ = turn.cos >= 0 ? front : back
        // El costado izquierdo asoma cuando la cara se va hacia la derecha, y al revés.
        let sideX = turn.sin >= 0 ? rect.minX : rect.maxX
        let face = turn.span((rect.minX, faceZ), (rect.maxX, faceZ), y: rect.minY, height: rect.height)
        let side = turn.span((sideX, back), (sideX, front), y: rect.minY, height: rect.height)
        if side.width > 0.01 {
            // Todo el contorno primero, para que entre las dos caras no quede una rendija.
            g.fill(Path(face.union(side)), with: shade(0.6 + (0.2 + sideGlow) * abs(turn.sin)))
        }
        if face.width > 0.01 {
            g.fill(Path(face), with: shade(0.8 + 0.2 * abs(turn.cos)))
        }
    }

    private static func draw(_ pose: Pose, in graphics: inout GraphicsContext, side: CGFloat) {
        let unit = side / 24
        var g = graphics
        g.scaleBy(x: unit, y: unit)
        // Inclinación, alrededor de la base (donde apoyan las patas).
        let pivot = CGPoint(x: 12 + pose.x, y: 20)
        g.translateBy(x: pivot.x, y: pivot.y)
        g.rotate(by: .degrees(pose.tilt))
        g.translateBy(x: -12, y: -20)
        drawDust(pose.puff, in: g)
        // Hundiéndose, lo que queda bajo el piso no se ve.
        if pose.y > 0 { g.clip(to: Path(CGRect(x: -24, y: -40, width: 72, height: 60))) }
        g.translateBy(x: 0, y: pose.y)

        // En una capa aparte, para que los ojos recorten solo al personaje.
        g.drawLayer { layer in
            drawParts(pose, Turn(degrees: pose.turn), in: layer)
        }
    }

    /// Dos nubecitas cuadradas a cada lado de las patas, que se abren y se desvanecen.
    private static func drawDust(_ progress: Double, in g: GraphicsContext) {
        guard progress > 0, progress < 1 else { return }
        let spread = CGFloat(ease(progress))
        let color = GraphicsContext.Shading.color(.white.opacity(0.75 * (1 - progress)))
        for direction in [-1.0, 1.0] as [CGFloat] {
            for (reach, rise, size) in [(6.5, 0.4, 1.7), (4.0, 3.2, 1.1)] as [(CGFloat, CGFloat, CGFloat)] {
                let x = 12 + direction * (9 + reach * spread)
                g.fill(Path(CGRect(x: x - size / 2, y: 20 - size - rise * spread, width: size, height: size)),
                       with: color)
            }
        }
    }

    /// De atrás hacia adelante: patas, el brazo del otro lado, el cuerpo con sus ojos y el brazo de acá.
    private static func drawParts(_ pose: Pose, _ turn: Turn, in g: GraphicsContext) {
        // Patas: al levantarse se acortan desde abajo, el cuerpo no se mueve.
        let legs = [4.487, 7.488, 15.0, 18.0].enumerated().map { index, legX in
            let height = max(0.4, 2.94 - pose.crouch - pose.legLift[index])
            return Block(rect: CGRect(x: legX, y: 17.06 + pose.crouch, width: 1.513, height: height),
                         z: legZ[index], depth: legDepth)
        }
        for leg in legs.sorted(by: { turn.depth($0.rect.midX, $0.z) < turn.depth($1.rect.midX, $1.z) }) {
            fill(leg, turn, in: g)
        }

        // Al agacharse baja todo menos las patas, que se acortan.
        var g = g
        g.translateBy(x: 0, y: pose.crouch)

        // Los brazos salen de los costados: el que está del lado visible va delante del cuerpo.
        let sides: [Double] = [-1, 1]
        let isInFront = { (side: Double) in CGFloat(side) * turn.sin < 0 }
        for side in sides where !isInFront(side) { drawArm(side, pose, turn, in: g) }

        let body = Block(rect: CGRect(x: 3, y: 5, width: 18, height: 12.08), depth: bodyDepth)
        fill(body, turn, in: g)
        // De espaldas no se ven los ojos.
        if turn.cos > 0.05 { drawEyes(pose, turn, in: g) }

        for side in sides where isInFront(side) { drawArm(side, pose, turn, in: g) }
    }

    /// Recortados en la cara de adelante (o en X), y angostándose con ella al girar.
    private static func drawEyes(_ pose: Pose, _ turn: Turn, in g: GraphicsContext) {
        let eyeX = min(max(pose.eyeX, -2.6), 2.6)
        let front = bodyDepth / 2

        if pose.xEyes >= 0.5 {
            for centerX in [6.75 + eyeX, 17.25 + eyeX] {
                var cross = Path()
                cross.move(to: CGPoint(x: turn.x(centerX - 1, front), y: 8.5))
                cross.addLine(to: CGPoint(x: turn.x(centerX + 1, front), y: 10.5))
                cross.move(to: CGPoint(x: turn.x(centerX + 1, front), y: 8.5))
                cross.addLine(to: CGPoint(x: turn.x(centerX - 1, front), y: 10.5))
                g.stroke(cross, with: .color(.black), style: StrokeStyle(lineWidth: 0.75, lineCap: .round))
            }
            return
        }

        var holes = g
        holes.blendMode = .destinationOut
        for (index, left) in [6 + eyeX, 16.51 + eyeX].enumerated() {
            let open = 2.85 * pose.eyeOpen
            // El guiño deja una rayita, un poco más ancha y abajo.
            let wink = index == 1 ? pose.wink : 0
            let height = open + (0.7 - open) * wink
            guard height > 0.05 else { continue }
            let y = 8.1 + (2.85 - height) / 2 + 0.5 * wink
            let eye = turn.span((left - 0.4 * wink, front), (left + 1.49 + 0.4 * wink, front), y: y, height: height)
            holes.fill(Path(eye), with: .color(.black))
        }
    }

    /// A los costados es un bloque de 3 × 3,1; al levantarse se afina y se estira hacia arriba pegado al
    /// cuerpo, hasta pasar un poco la cabeza. El saludo lo inclina hacia afuera.
    private static func drawArm(_ side: Double, _ pose: Pose, _ turn: Turn, in g: GraphicsContext) {
        let raise = CGFloat(side < 0 ? pose.armLeft : pose.armRight)
        let width = 3 - 1.3 * raise
        let top = 10.95 - 7.2 * raise
        let bottom = 14.05 - 3 * raise
        let shoulderX: CGFloat = side < 0 ? 3 : 21
        let block = Block(rect: CGRect(x: side < 0 ? shoulderX - width : shoulderX, y: top,
                                       width: width, height: bottom - top),
                          depth: armDepth)
        var arm = g
        let shoulder = CGPoint(x: turn.x(shoulderX, 0), y: bottom)
        arm.translateBy(x: shoulder.x, y: shoulder.y)
        arm.rotate(by: .degrees(side * -pose.wave * Double(raise) * Double(turn.cos)))
        arm.translateBy(x: -shoulder.x, y: -shoulder.y)
        // Más claro que el costado del cuerpo, para que de perfil se distinga contra él.
        fill(block, turn, in: arm, sideGlow: 0.18)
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
