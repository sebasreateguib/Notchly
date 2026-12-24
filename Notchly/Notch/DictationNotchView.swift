import SwiftUI

// El dictado en el notch cerrado, inspirado en Glance: a la izquierda, lo que está pasando, que se escribe
// solo; a la derecha, una llama de puntitos que crece con tu voz. Con LARP mode, además, la luz de
// alrededor (DictationGlowView).

/// Los colores y el texto de cada momento.
@MainActor
extension DictationPhase {
    /// Al escuchar se turnan dos textos: uno en cada dictado.
    var message: String {
        switch self {
        case .listening: DictationService.turn % 2 == 0 ? "Go ahead…" : "I'm all ears…"
        case .transcribing: "Writing…"
        case .failed: "Lost you there"
        case .notUnderstood: "Didn't catch that"
        case .noMicrophone: "Can't hear you"
        }
    }

    /// El color de su luz; al escuchar no es uno solo (`DictationGlowView.rainbow`).
    var tint: Color {
        switch self {
        case .listening: Color(red: 0.85, green: 0.35, blue: 0.75)
        case .transcribing: Color(red: 1, green: 0.62, blue: 0.16)
        case .failed, .notUnderstood, .noMicrophone: Color(red: 0.96, green: 0.45, blue: 0.40)
        }
    }

    /// Letras por segundo. Lo demás se ve poco rato.
    var typingSpeed: Double { self == .listening ? 18 : 32 }
}

struct DictationNotchView: View {
    let phase: DictationPhase

    var body: some View {
        DynamicCompactLayout(leadingPadding: 18, trailingPadding: 13) {
            TypedMessage(phase: phase)
                .id(phase)
                .transition(.identity)
        } trailing: {
            DictationFlame(phase: phase)
                .frame(width: DictationFlame.size.width, height: DictationFlame.size.height)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(phase.message)
    }
}

/// El texto que se escribe solo. Delante de la última letra va una de color que todavía no se decide.
private struct TypedMessage: View {
    let phase: DictationPhase
    @State private var start = Date()

    private static let scramble = Array("aeimnrstuw")

    var body: some View {
        let letters = Array(phase.message)
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: isTyped(letters.count, at: Date()))) { context in
            let count = min(letters.count, Int(context.date.timeIntervalSince(start) * phase.typingSpeed))
            HStack(spacing: 0) {
                Text(String(letters[..<max(0, count)]))
                    .foregroundStyle(.white)
                if count < letters.count {
                    Text(String(Self.scramble[Int(context.date.timeIntervalSinceReferenceDate * 24) % Self.scramble.count]))
                        .foregroundStyle(LinearGradient(colors: [phase == .listening ? .orange : phase.tint, phase.tint],
                                                        startPoint: .top, endPoint: .bottom))
                        .blur(radius: 0.4)
                }
            }
        }
        .font(.system(size: 12.5, weight: .medium).italic())
        .lineLimit(1)
        .fixedSize()
        // Al terminar de escribirse, el reloj se detiene.
        .task {
            try? await Task.sleep(for: .seconds(Double(letters.count) / phase.typingSpeed + 0.1))
            isDone = true
        }
    }

    @State private var isDone = false
    private func isTyped(_ count: Int, at date: Date) -> Bool { isDone }
}

/// La llama: una trama de puntos muy juntos, cada uno más grande y claro cuanto más cerca del centro. Se
/// abre con tu voz; mientras se transcribe, una brasa la recorre de lado a lado.
struct DictationFlame: View {
    let phase: DictationPhase
    static let size = CGSize(width: 80, height: 26)
    /// Distancia entre puntos.
    private static let pitch: CGFloat = 2.25

    @State private var phaseStart = Date()
    @State private var previous: DictationPhase?

    var body: some View {
        AwakeTimeline(minimumInterval: 1.0 / 60) { date in
            Canvas { graphics, size in
                draw(&graphics, size: size, at: date)
            }
        }
        .onChange(of: phase) { old, _ in
            previous = old
            phaseStart = Date()
        }
    }

    /// Alto de la llama (la mitad, en puntos).
    private func height(_ phase: DictationPhase, at date: Date) -> Double {
        switch phase {
        case .listening: 1.7 + 5.8 * DictationMeter.shared.level(at: date)
        case .transcribing: 3.6
        case .failed, .notUnderstood, .noMicrophone: 2.6
        }
    }

    /// Los puntos de afuera y los del centro.
    private static func colors(_ phase: DictationPhase) -> (outer: SIMD3<Double>, core: SIMD3<Double>) {
        switch phase {
        case .listening, .transcribing: ([0.86, 0.40, 0.09], [1, 0.77, 0.45])
        case .failed, .notUnderstood, .noMicrophone: ([0.62, 0.22, 0.18], [0.98, 0.64, 0.57])
        }
    }

    private func draw(_ graphics: inout GraphicsContext, size: CGSize, at date: Date) {
        let time = date.timeIntervalSinceReferenceDate
        let elapsed = date.timeIntervalSince(phaseStart)
        // De un momento al siguiente, el alto y el color se cruzan.
        let blend = previous == nil ? 1 : min(1, max(0, elapsed / 0.25))
        let from = previous ?? phase
        let tall = height(from, at: date) + (height(phase, at: date) - height(from, at: date)) * blend
        let old = Self.colors(from), new = Self.colors(phase)
        let outer = old.outer + (new.outer - old.outer) * blend
        let core = old.core + (new.core - old.core) * blend

        let voice = phase == .listening ? DictationMeter.shared.level(at: date) : 0
        let wide = 16.5 + 2.5 * voice
        // Con la voz se ladea y se corre un poco, como una llama.
        let tilt = 0.09 * voice * sin(time * 5.3)
        let drift = 4 * voice * sin(time * 3.1)
        // La brasa cruza en 0,9 s y vuelve a entrar.
        let ember = phase == .transcribing ? -30 + 60 * (elapsed / 0.9).truncatingRemainder(dividingBy: 1) : nil

        let columns = Int(size.width / Self.pitch / 2), rows = Int(size.height / Self.pitch / 2)
        for row in -rows...rows {
            for column in -columns...columns {
                // Las filas impares van corridas medio paso, como una trama de imprenta.
                let x = (Double(column) + (row.isMultiple(of: 2) ? 0 : 0.5)) * Self.pitch
                let y = Double(row) * Self.pitch
                let dx = (x - drift) / wide, dy = (y - tilt * x) / tall
                var heat = exp(-(dx * dx + dy * dy) / 1.6)
                var glow = 0.0
                if let ember {
                    let ex = (x - ember) / 5, ey = y / 4.6
                    glow = 0.95 * exp(-(ex * ex + ey * ey)) * (1 - pow(abs(ember) / 32, 4))
                    heat = max(heat, glow)
                }
                guard heat > 0.035 else { continue }
                var color = outer + (core - outer) * pow(min(1, heat), 1.6)
                // La brasa es más roja que la llama.
                color += (SIMD3(1, 0.52, 0.24) - color) * min(1, glow)
                let radius = Self.pitch * (0.2 + 0.36 * min(1, heat * 1.4))
                let rect = CGRect(x: size.width / 2 + x - radius, y: size.height / 2 + y - radius,
                                  width: 2 * radius, height: 2 * radius)
                graphics.fill(Path(ellipseIn: rect),
                              with: .color(Color(red: color.x, green: color.y, blue: color.z)
                                .opacity(min(1, 0.12 + heat * 1.25))))
            }
        }
    }
}

// MARK: - La luz de alrededor

/// La luz del dictado (solo con LARP mode), sobre el mismo contorno que la de los agentes:
/// - **Escuchando**: los colores del arcoíris se deslizan por el borde y, bajo el notch, la luz se abomba
///   con tu voz.
/// - **Transcribiendo** (solo si tarda): naranja, que nace en el centro y se abre hacia los lados.
/// - **Falló**: coral y a media luz, en todo el contorno: avisa sin alarmar.
struct DictationGlowLayer: View {
    let phase: DictationPhase?
    let notch: CGSize
    let radii: GlowRadii
    let width: CGFloat
    let resize: Animation

    /// Al irse, la última luz sigue puesta mientras se apaga.
    @State private var held: DictationPhase?
    @State private var previous: DictationPhase?
    @State private var phaseStart = Date()

    var body: some View {
        ZStack {
            if let shown = phase ?? held {
                AwakeTimeline(minimumInterval: 1.0 / 60) { date in
                    DictationGlowCanvas(phase: shown, previous: previous, notch: notch, radii: radii, width: width,
                                        elapsed: date.timeIntervalSince(phaseStart),
                                        time: date.timeIntervalSinceReferenceDate,
                                        voice: DictationMeter.shared.level(at: date))
                }
                .animation(resize, value: notch)
                .animation(resize, value: radii)
                .opacity(phase == nil ? 0 : 1)
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: phase == nil ? 0.35 : 0.2), value: phase == nil)
        .onChange(of: phase, initial: true) { old, new in
            guard let new else { return }
            previous = old == new ? nil : old
            phaseStart = Date()
            held = new
        }
        .task(id: phase) {
            guard phase == nil, held != nil else { return }
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { held = nil }
        }
    }
}

private struct DictationGlowCanvas: View, Animatable {
    let phase: DictationPhase
    let previous: DictationPhase?
    var notch: CGSize
    var radii: GlowRadii
    let width: CGFloat
    let elapsed: TimeInterval
    let time: TimeInterval
    let voice: Double

    /// De izquierda a derecha; el primero y el último son iguales, para que se repita sin cortes.
    private static let rainbow = [
        Color(red: 1, green: 0.30, blue: 0.52), Color(red: 0.72, green: 0.28, blue: 0.86),
        Color(red: 0.36, green: 0.42, blue: 1), Color(red: 0.10, green: 0.74, blue: 0.80),
        Color(red: 1, green: 0.58, blue: 0.36), Color(red: 1, green: 0.30, blue: 0.52),
    ]
    private static let depth: CGFloat = 90

    nonisolated var animatableData: AnimatablePair<CGSize.AnimatableData, GlowRadii.AnimatableData> {
        get { AnimatablePair(notch.animatableData, radii.animatableData) }
        set {
            notch.animatableData = newValue.first
            radii.animatableData = newValue.second
        }
    }

    var body: some View {
        Canvas { graphics, _ in
            // Lo de antes se apaga mientras entra lo nuevo.
            if let previous, elapsed < 0.3 {
                draw(&graphics, previous, reach: 0.5, strength: 1 - elapsed / 0.3)
            }
            let enter = min(1, max(0, elapsed / 0.3))
            draw(&graphics, phase, reach: phase == .transcribing ? transcribingReach : 0.5, strength: enter)
        }
        .frame(width: width, height: notch.height + Self.depth)
        // Fuerte alrededor del notch; por el borde de la pantalla se va perdiendo.
        .mask {
            let half = (notch.width / 2 + 24) / max(1, width), far = min(0.5, half + 0.16)
            LinearGradient(stops: [
                .init(color: .white.opacity(0.12), location: 0), .init(color: .white.opacity(0.4), location: 0.5 - far),
                .init(color: .white, location: 0.5 - half), .init(color: .white, location: 0.5 + half),
                .init(color: .white.opacity(0.4), location: 0.5 + far), .init(color: .white.opacity(0.12), location: 1),
            ], startPoint: .leading, endPoint: .trailing)
        }
        .allowsHitTesting(false)
    }

    /// Cuánto del contorno, a cada lado del centro: se abre rápido y sigue avanzando si tarda.
    private var transcribingReach: Double {
        let notchPart = Double((notch.width / 2 + notch.height) / max(1, width + 2 * notch.height))
        let open = 1 - pow(1 - min(1, elapsed / 0.55), 3)
        return min(0.5, notchPart * (0.12 + 0.95 * open) + 0.03 * max(0, elapsed - 0.55))
    }

    private func draw(_ graphics: inout GraphicsContext, _ phase: DictationPhase, reach: Double, strength: Double) {
        guard strength > 0.01 else { return }
        let strength = phase.isFailure ? strength * 0.55 : strength
        let outline = EdgeGlowView.outline(width: width, notch: notch, radii: radii)
        let line = reach >= 0.5 ? outline : outline.trimmedPath(from: 0.5 - reach, to: 0.5 + reach)
        let shading = shading(phase)

        func stroke(_ lineWidth: CGFloat, blur: CGFloat, opacity: Double) {
            var g = graphics
            g.opacity = opacity * strength
            g.addFilter(.blur(radius: blur))
            g.stroke(line, with: shading, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
        }

        if phase == .listening {
            // El abombado: media elipse bajo el notch, que baja con la voz.
            // Son tres, cada una más chica y fuerte: así se desvanece hacia abajo en vez de cortarse.
            let domeWidth = notch.width * (0.64 + 0.08 * voice), domeDepth = 18 + 28 * voice
            for (size, blur, opacity) in [(1.0, 12.0, 0.4), (0.7, 9.0, 0.42), (0.4, 7.0, 0.42)] {
                var g = graphics
                g.opacity = opacity * (0.75 + 0.35 * voice) * strength
                g.addFilter(.blur(radius: blur))
                let wide = domeWidth * (0.8 + 0.2 * size), deep = domeDepth * size
                g.fill(Path(ellipseIn: CGRect(x: (width - wide) / 2, y: notch.height - deep,
                                              width: wide, height: 2 * deep)), with: shading)
            }
        } else {
            stroke(40, blur: 15, opacity: 0.5)
        }
        stroke(20, blur: 8, opacity: 0.6)
        stroke(7, blur: 3, opacity: 0.85)
        stroke(2.6, blur: 0.7, opacity: 1)
        // Un filo claro pegado al borde.
        var edge = graphics
        edge.opacity = 0.4 * strength
        edge.addFilter(.blur(radius: 0.5))
        edge.stroke(line, with: .color(.white), lineWidth: 1)
    }

    private func shading(_ phase: DictationPhase) -> GraphicsContext.Shading {
        guard phase == .listening else { return .color(phase.tint) }
        // Una vuelta de colores mide un poco más que el notch y avanza hacia la derecha.
        let band = notch.width * 1.35
        let start = width / 2 - band / 2 + band * (time / 5).truncatingRemainder(dividingBy: 1)
        return .linearGradient(Gradient(colors: Self.rainbow), startPoint: CGPoint(x: start, y: 0),
                               endPoint: CGPoint(x: start + band, y: 0), options: .repeat)
    }
}
