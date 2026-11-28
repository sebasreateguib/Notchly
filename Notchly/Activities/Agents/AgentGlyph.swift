import SwiftUI

/// La mascota del agente: un personaje pixel-art propio de Notchly (un frijolito con antena),
/// animado cuadro a cuadro según lo que hace el agente, como los spinners de la terminal.
///
/// Es un dibujo original, en el color del agente (naranja para Claude). No copia mascotas ni logos
/// de otras empresas. Si el usuario elige un icono en Ajustes → Agentes (AgentIconLibrary), se usa
/// ese, animado con AnimatedAgentIcon.
///
/// | Estado | Animación |
/// |---|---|
/// | Esperando | parpadea cada tanto |
/// | Pensando | la antena titila y el cuerpo sube y baja despacio |
/// | Leyendo | los ojos recorren de lado a lado |
/// | Editando | rebota rápido y saltan chispitas al costado, como tecleando |
/// | Ejecutando | camina en el lugar |
/// | Te necesita | salta con un "!" amarillo |
/// | Terminado | ojos felices y antena verde |
/// | Error | ojos en X y tiembla |
struct AgentGlyph: View {
    let agent: AgentKind
    let state: AgentState
    /// Alto en puntos. Conviene un múltiplo de 1.5 para que cada pixel caiga entero en pantalla.
    var size: CGFloat = 20
    /// Se mantiene por compatibilidad: la mascota siempre se anima.
    var showsHalo = true

    var body: some View {
        let library = AgentIconLibrary.shared
        // Claude Code: dibujado a mano por partes, para animar ojos, brazos y patas (ClaudeCritter).
        // Si elegiste otro icono en Ajustes → Agentes, se usa ese.
        if agent == .claude, !library.hasUserIcon(for: .claude) {
            ClaudeCritter(state: state, size: size)
        } else if let image = library.icon(for: agent) {
            // Solo el logo de Claude se anima; los de los demás agentes quedan quietos.
            AnimatedAgentIcon(image: image, state: state, size: size, animated: agent == .claude)
        } else {
            mascot
        }
    }

    private var mascot: some View {
        let cell = size / CGFloat(PixelSprite.rows)
        return TimelineView(.periodic(from: .now, by: 1.0 / PixelSprite.fps)) { context in
            let frame = PixelSprite.frame(for: state, at: context.date.timeIntervalSinceReferenceDate)
            Canvas { graphics, _ in
                for pixel in frame.pixels {
                    let rect = CGRect(x: CGFloat(pixel.x + frame.offset.x) * cell,
                                      y: CGFloat(pixel.y + frame.offset.y + PixelSprite.headroom) * cell,
                                      width: cell, height: cell)
                    graphics.fill(Path(rect), with: .color(color(pixel.kind)))
                }
            }
            .frame(width: CGFloat(PixelSprite.columns) * cell,
                   height: CGFloat(PixelSprite.rows + PixelSprite.headroom) * cell)
        }
        .frame(height: size)
    }

    private func color(_ kind: PixelSprite.Kind) -> Color {
        switch kind {
        case .body: AgentSession.claudeOrange
        case .eye: .black
        case .tip:
            switch state {
            case .waiting: .yellow
            case .done: .green
            case .error: .red
            default: Color(red: 1, green: 0.72, blue: 0.55)
            }
        case .dimTip: AgentSession.claudeOrange.opacity(0.45)
        case .alert: .yellow
        case .spark: .white.opacity(0.85)
        }
    }
}

/// El dibujo y sus cuadros. 12 × 10 pixeles, más 2 filas libres arriba para los saltos.
private enum PixelSprite {
    static let columns = 12
    static let rows = 10
    static let headroom = 2
    static let fps = 8.0

    enum Kind { case body, eye, tip, dimTip, alert, spark }

    struct Pixel {
        let x: Int
        let y: Int
        let kind: Kind
    }

    struct Frame {
        var pixels: [Pixel]
        var offset: (x: Int, y: Int) = (0, 0)
    }

    /// `*` punta de la antena · `#` cuerpo · `o` ojo · `.` vacío.
    private static let base = [
        "......*.....",
        "......#.....",
        "....#####...",
        "...#######..",
        "..#########.",
        "..##o###o##.",
        "..##o###o##.",
        "..#########.",
        "...#######..",
        "...##...##..",
    ]

    /// Patas para caminar.
    private static let feet = ["...##...##..", "..##.....##.", "....##.##..."]

    static func frame(for state: AgentState, at time: TimeInterval) -> Frame {
        let tick = Int(time * fps)
        var grid = base

        switch state {
        case .idle:
            // Parpadea un cuadro cada ~3 s.
            if tick % 24 == 0 { closeEyes(&grid) }
            return Frame(pixels: pixels(grid))

        case .thinking:
            // La antena titila y el cuerpo sube y baja.
            var frame = Frame(pixels: pixels(grid, dimTip: tick % 6 >= 3))
            frame.offset.y = tick % 8 < 4 ? 0 : -1
            return frame

        case .reading:
            // Los ojos van de izquierda a derecha y vuelven.
            let shift = [-1, 0, 1, 0][(tick / 2) % 4]
            moveEyes(&grid, by: shift)
            return Frame(pixels: pixels(grid))

        case .editing:
            // Rebote rápido y una chispa al costado que cambia de lado.
            var frame = Frame(pixels: pixels(grid, dimTip: tick % 2 == 0))
            frame.offset.y = tick % 2 == 0 ? 0 : -1
            let spark = tick % 4 < 2 ? Pixel(x: 0, y: 4, kind: .spark) : Pixel(x: 11, y: 3, kind: .spark)
            frame.pixels.append(spark)
            return frame

        case .running:
            // Camina en el lugar.
            grid[9] = feet[tick % feet.count]
            var frame = Frame(pixels: pixels(grid))
            frame.offset.y = tick % 2 == 0 ? 0 : -1
            return frame

        case .waiting:
            // Salta, con un "!" al lado.
            var frame = Frame(pixels: pixels(grid))
            frame.offset.y = [0, -1, -2, -1][tick % 4]
            frame.pixels += [Pixel(x: 10, y: -2, kind: .alert), Pixel(x: 10, y: -1, kind: .alert),
                             Pixel(x: 10, y: 0, kind: .alert), Pixel(x: 10, y: 2, kind: .alert)]
            return frame

        case .done:
            // Ojos felices (^ ^) y un saltito de vez en cuando.
            happyEyes(&grid)
            var frame = Frame(pixels: pixels(grid))
            frame.offset.y = tick % 16 < 2 ? -1 : 0
            return frame

        case .error:
            // Ojos en X y tiembla.
            crossEyes(&grid)
            var frame = Frame(pixels: pixels(grid))
            frame.offset.x = [0, -1, 0, 1][tick % 4]
            return frame
        }
    }

    // MARK: - Ojos

    private static func closeEyes(_ grid: inout [String]) {
        grid[5] = grid[5].replacingOccurrences(of: "o", with: "#")
    }

    private static func moveEyes(_ grid: inout [String], by shift: Int) {
        guard shift != 0 else { return }
        for row in [5, 6] {
            var chars = Array(grid[row].replacingOccurrences(of: "o", with: "#"))
            chars[4 + shift] = "o"
            chars[8 + shift] = "o"
            grid[row] = String(chars)
        }
    }

    /// Arquitos: el ojo arriba al centro y abajo a los costados.
    private static func happyEyes(_ grid: inout [String]) {
        var top = Array(grid[5].replacingOccurrences(of: "o", with: "#"))
        top[4] = "o"; top[8] = "o"
        var bottom = Array(grid[6].replacingOccurrences(of: "o", with: "#"))
        bottom[3] = "o"; bottom[5] = "o"; bottom[7] = "o"; bottom[9] = "o"
        grid[5] = String(top)
        grid[6] = String(bottom)
    }

    private static func crossEyes(_ grid: inout [String]) {
        var top = Array(grid[5]), bottom = Array(grid[6])
        top[3] = "o"; top[4] = "#"; top[5] = "o"; top[7] = "o"; top[8] = "#"; top[9] = "o"
        bottom[3] = "#"; bottom[4] = "o"; bottom[5] = "#"; bottom[7] = "#"; bottom[8] = "o"; bottom[9] = "#"
        grid[5] = String(top)
        grid[6] = String(bottom)
    }

    // MARK: - Grilla a pixeles

    private static func pixels(_ grid: [String], dimTip: Bool = false) -> [Pixel] {
        var result: [Pixel] = []
        for (y, row) in grid.enumerated() {
            for (x, char) in row.enumerated() {
                switch char {
                case "#": result.append(Pixel(x: x, y: y, kind: .body))
                case "o": result.append(Pixel(x: x, y: y, kind: .eye))
                case "*": result.append(Pixel(x: x, y: y, kind: dimTip ? .dimTip : .tip))
                default: break
                }
            }
        }
        return result
    }
}

/// Lo que se ve en el ala derecha del notch cerrado mientras hay un agente: tres puntos que saltan
/// uno detrás de otro, como cuando alguien está escribiendo un mensaje.
/// - Trabajando: saltan en el color del agente (un ciclo de 1 s, cada punto 0,15 s después del anterior).
/// - Te necesita: quietos en amarillo, parpadeando los tres juntos.
/// - Terminado o falló: quietos en verde o rojo.
/// Con más de un agente activo, el número va a la derecha de los puntos.
struct AgentActivityIndicator: View {
    let state: AgentState
    var color: Color? = nil
    /// Alto de referencia: cada punto mide el 22 % y el espacio entre ellos el 10 %.
    var size: CGFloat = 14
    /// Agentes trabajando o esperándote.
    var count = 1

    private var tint: Color { color ?? state.tint }
    private static let period = 1.0
    private static let delays = [0.0, 0.15, 0.3]

    var body: some View {
        let dot = size * 0.22
        HStack(spacing: size * 0.14) {
            TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !state.isWorking && state != .waiting)) { context in
                let time = context.date.timeIntervalSinceReferenceDate
                HStack(spacing: size * 0.1) {
                    ForEach(Self.delays.indices, id: \.self) { index in
                        let hop = hop(at: time - Self.delays[index])
                        Circle()
                            .fill(tint)
                            .frame(width: dot, height: dot)
                            .offset(y: -dot * 0.45 * hop)
                            .opacity(opacity(hop: hop, at: time))
                    }
                }
                .frame(height: size)
            }
            if count > 1 {
                Text("\(min(count, 9))")
                    .font(.system(size: size * 0.55, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.75))
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.smooth(duration: 0.25), value: count)
    }

    /// 0 abajo, 1 arriba. Sube y baja en el primer 60 % del ciclo y descansa el resto.
    private func hop(at time: TimeInterval) -> CGFloat {
        guard state.isWorking else { return 0 }
        let phase = time.truncatingRemainder(dividingBy: Self.period) / Self.period
        let p = phase < 0 ? phase + 1 : phase
        guard p < 0.6 else { return 0 }
        return CGFloat(sin(p / 0.6 * .pi))
    }

    private func opacity(hop: CGFloat, at time: TimeInterval) -> Double {
        switch state {
        case .waiting: 0.4 + 0.6 * (sin(time * 5) + 1) / 2
        case .done, .error: 1
        default: 0.45 + 0.55 * Double(hop)
        }
    }
}
