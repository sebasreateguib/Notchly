import Foundation

/// Los gestos sueltos del personaje, inspirados en los que hace el de Claude Code en su pantalla de
/// inicio (salto, guiño, estornudo, escondidas…). Cada uno dura un momento y se suma a la pose del
/// estado: empieza y termina donde esta estaba, así nada salta.
enum ClaudeGesture: CaseIterable {
    case jump, celebrate, turn, coinHop, wink, boop, sneeze, tap, peekaboo, drop

    var duration: TimeInterval {
        switch self {
        case .jump: 0.9
        case .celebrate: 1.75
        case .turn: 1.8
        case .coinHop: 1.3
        case .wink: 0.9
        case .boop: 1
        case .sneeze: 1.5
        case .tap: 1.3
        case .peekaboo: 2.3
        case .drop: 1.4
        }
    }

    /// Cambia `pose` como toca `t` segundos después de empezar.
    func apply(to pose: inout ClaudeCritter.Pose, at t: TimeInterval) {
        guard t >= 0, t < duration else { return }
        /// Valor entre puntos (segundo, valor).
        func track(_ keys: [(Double, Double)]) -> CGFloat { CGFloat(ClaudeCritter.keyframes(keys, t)) }
        /// Lleva un valor de la pose hacia `target`: entra y sale de a poco entre `from` y `to`.
        func hold<T: BinaryFloatingPoint>(_ value: inout T, _ target: Double, from: Double, to: Double) {
            let weight = Double(track([(0, 0), (from, 0), (from + 0.09, 1), (to, 1), (to + 0.12, 0)]))
            value += (T(target) - value) * T(weight)
        }
        /// El polvo que levanta al caer.
        func dust(at start: Double) {
            let progress = (t - start) / 0.35
            if progress > 0, progress < 1 { pose.puff = progress }
        }
        /// Se agacha para tomar impulso, salta y cae. `start`: cuándo empieza a agacharse.
        func hop(at start: Double, height: Double) {
            let keys = { (list: [(Double, Double)]) in
                CGFloat(ClaudeCritter.keyframes([(0, 0)] + list.map { (start + $0.0, $0.1) }, t))
            }
            pose.crouch += keys([(0, 0), (0.12, 1.4), (0.2, 0), (0.54, 0), (0.62, 1.3), (0.74, 0)])
            pose.y -= keys([(0.14, 0), (0.28, height * 0.85), (0.35, height), (0.43, height * 0.8), (0.56, 0)])
            dust(at: start + 0.56)
        }

        switch self {
        case .jump:
            hop(at: 0, height: 4.5)
            hold(&pose.armLeft, 1, from: 0.1, to: 0.5)
            hold(&pose.armRight, 1, from: 0.1, to: 0.5)

        case .celebrate:
            // Dos saltos seguidos con los brazos arriba.
            hop(at: t < 0.8 ? 0 : 0.8, height: 4.5)
            hold(&pose.armLeft, 1, from: 0.1, to: 1.45)
            hold(&pose.armRight, 1, from: 0.1, to: 1.45)

        case .turn:
            // Una vuelta completa con los brazos arriba.
            pose.turn += ClaudeCritter.ease(t / 0.9) * 360
            hold(&pose.armLeft, 1, from: 0.05, to: 1.4)
            hold(&pose.armRight, 1, from: 0.05, to: 1.4)

        case .coinHop:
            // Salta alto y da la vuelta en el aire.
            hop(at: 0, height: 6)
            pose.turn += ClaudeCritter.ease((t - 0.15) / 0.4) * 360
            hold(&pose.armLeft, 1, from: 0.1, to: 0.8)
            hold(&pose.armRight, 1, from: 0.1, to: 0.8)

        case .wink:
            hold(&pose.wink, 1, from: 0.1, to: 0.65)
            pose.tilt += Double(track([(0, 0), (0.18, 6), (0.65, 6), (0.85, 0)]))

        case .boop:
            // Como si le tocaran la cabeza: se aplasta, cierra los ojos y mira quién fue.
            pose.crouch += track([(0, 0), (0.08, 1.8), (0.28, 1.8), (0.4, 0)])
            hold(&pose.eyeOpen, 0.22, from: 0, to: 0.28)
            hold(&pose.eyeX, -1.8, from: 0.45, to: 0.78)
            dust(at: 0.08)

        case .sneeze:
            // Toma aire echándose atrás… y ¡achís!
            pose.tilt += Double(track([(0, 0), (0.45, -9), (0.55, -9), (0.64, 8), (0.85, 4), (1.1, 0)]))
            pose.y -= track([(0.55, 0), (0.66, 2), (0.8, 0)])
            pose.crouch += track([(0.76, 0), (0.84, 1.6), (1.05, 1.6), (1.2, 0)])
            hold(&pose.armLeft, 0.8, from: 0.15, to: 0.55)
            hold(&pose.armRight, 0.8, from: 0.15, to: 0.55)
            hold(&pose.eyeOpen, 0.22, from: 0.15, to: 1.15)
            dust(at: 0.66)

        case .tap:
            // Mira rápido de un lado al otro y levanta los brazos: ¡ya sé!
            hold(&pose.eyeX, -1.8, from: 0, to: 0.12)
            hold(&pose.eyeX, 1.8, from: 0.2, to: 0.32)
            hold(&pose.eyeX, -1.8, from: 0.4, to: 0.52)
            hold(&pose.eyeX, 1.8, from: 0.6, to: 0.68)
            hold(&pose.armLeft, 1, from: 0.78, to: 1.1)
            hold(&pose.armRight, 1, from: 0.78, to: 1.1)
            pose.y -= track([(0.76, 0), (0.9, 2), (1.06, 0)])

        case .peekaboo:
            // Se esconde bajo el piso, asoma a mirar y sale de golpe.
            pose.y += track([(0, 0), (0.3, 16), (0.55, 16), (0.72, 8.5), (1.5, 8.5), (1.68, -3.5), (1.86, 0)])
            hold(&pose.eyeX, 1.8, from: 0.8, to: 1.02)
            hold(&pose.eyeX, -1.8, from: 1.12, to: 1.38)
            hold(&pose.armLeft, 1, from: 1.55, to: 2)
            hold(&pose.armRight, 1, from: 1.55, to: 2)
            dust(at: 1.86)

        case .drop:
            // Sale disparado hacia arriba y cae de golpe.
            pose.crouch += track([(0, 0), (0.15, 1.6), (0.24, 0), (0.7, 0), (0.77, 2), (1, 2), (1.18, 0)])
            pose.y -= track([(0.17, 0), (0.34, 7), (0.5, 8), (0.62, 6), (0.74, 0)])
            hold(&pose.armLeft, 1, from: 0.2, to: 0.66)
            hold(&pose.armRight, 1, from: 0.2, to: 0.66)
            hold(&pose.eyeOpen, 0.22, from: 0.74, to: 1.05)
            dust(at: 0.74)
        }
    }

    // MARK: - Cuándo sale cada uno

    /// Cada cuánto hace un gesto en cada estado y cuáles. Ninguno mientras camina (editando) ni con error.
    private static func routine(for state: AgentState) -> (every: TimeInterval, gestures: [ClaudeGesture])? {
        switch state {
        case .idle: (6, [.wink, .peekaboo, .jump, .sneeze, .turn, .boop, .drop, .tap, .coinHop])
        case .thinking: (8, [.tap, .wink, .turn, .boop, .jump, .sneeze])
        case .reading: (9, [.wink, .jump, .boop])
        case .running: (8, [.jump, .coinHop, .turn])
        case .waiting: (4, [.jump])
        case .done: (7, [.wink, .jump])
        case .editing, .error: nil
        }
    }

    /// El gesto que toca ahora y hace cuánto empezó. El reloj es el de siempre, no el del estado: en una
    /// tarea el estado cambia cada pocos segundos y así los gestos igual alcanzan a salir. `seed` hace
    /// que dos personajes no vayan a la par.
    static func routine(for state: AgentState, time: TimeInterval, seed: Int) -> (ClaudeGesture, TimeInterval)? {
        guard let (period, gestures) = routine(for: state) else { return nil }
        let shifted = time + Double(seed % 97) / 10
        let slot = Int(shifted / period)
        return (gestures[(slot + seed) % gestures.count], shifted - Double(slot) * period)
    }

    /// Cómo celebra al terminar: cambia de una tarea a otra.
    static func celebration(seed: Int) -> ClaudeGesture {
        let options: [ClaudeGesture] = [.turn, .celebrate, .coinHop]
        return options[seed % options.count]
    }
}
