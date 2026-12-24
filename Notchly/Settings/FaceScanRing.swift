import SwiftUI

/// El registro de tu cara, como en el iPhone: la cámara en un círculo y, alrededor, un anillo de rayitas que
/// se estiran y se ponen verdes conforme avanza. Al terminar dan un latido y sale el visto.
struct FaceScanRing<Camera: View>: View {
    /// De 0 a 1.
    let progress: Double
    /// Hay una cara bien puesta. Si no, el avance espera y una luz da vueltas, buscándote.
    let isSeeing: Bool
    let isDone: Bool
    @ViewBuilder let camera: Camera

    private let cameraSize: CGFloat = 196

    var body: some View {
        ZStack {
            camera
                .frame(width: cameraSize, height: cameraSize)
                .overlay(Color.black.opacity(isDone ? 0.6 : isSeeing ? 0 : 0.28))
                .clipShape(Circle())
                .animation(.smooth(duration: 0.35), value: isSeeing)
            AwakeTimeline(minimumInterval: 1.0 / 60) { date in
                FaceScanTicks(progress: progress, seeing: isSeeing || isDone ? 1 : 0, done: isDone ? 1 : 0,
                              time: date.timeIntervalSinceReferenceDate, innerRadius: cameraSize / 2 + 9)
            }
            .animation(.smooth(duration: 0.5), value: progress)
            .animation(.smooth(duration: 0.35), value: isSeeing)
            .animation(.smooth(duration: 0.8).delay(0.15), value: isDone)
            Checkmark()
                .trim(from: 0, to: isDone ? 1 : 0)
                .stroke(FaceScanTicks.green, style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
                .frame(width: 62, height: 46)
                .opacity(isDone ? 1 : 0)
                .animation(.easeOut(duration: 0.35).delay(0.3), value: isDone)
        }
        .frame(width: 264, height: 264)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Face scan")
        .accessibilityValue(progress.formatted(.percent.precision(.fractionLength(0))))
    }
}

private struct FaceScanTicks: View, Animatable {
    var progress: Double
    var seeing: Double
    /// De 0 a 1 al terminar: a la mitad, las rayitas llegan a lo más largo.
    var done: Double
    let time: TimeInterval
    let innerRadius: CGFloat

    static let green = Color(red: 0.20, green: 0.84, blue: 0.36)
    private static let count = 96

    nonisolated var animatableData: AnimatablePair<Double, AnimatablePair<Double, Double>> {
        get { AnimatablePair(progress, AnimatablePair(seeing, done)) }
        set {
            progress = newValue.first
            seeing = newValue.second.first
            done = newValue.second.second
        }
    }

    var body: some View {
        Canvas { graphics, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            // Un poco más del total, para que la última también termine de encenderse.
            let front = progress * Double(Self.count + 4)
            let sweep = (time / 2.2).truncatingRemainder(dividingBy: 1) * Double(Self.count)
            for index in 0..<Self.count {
                let position = Double(index)
                let fill = min(1, max(0, (front - position) / 4))
                let lit = fill * fill * (3 - 2 * fill)
                // Las que se acaban de encender sobresalen; las que ya quedaron atrás se asientan.
                let crest = progress > 0 ? lit * exp(-pow((front - position - 4) / 7, 2)) * seeing * (1 - done) : 0
                let pulse = sin(.pi * done)
                // Buscándote: una luz con cola que da vueltas por las apagadas.
                let behind = (sweep - position + Double(Self.count)).truncatingRemainder(dividingBy: Double(Self.count))
                let glow = (1 - seeing) * exp(-behind / 12)

                let length = 8 + 5 * lit + 5 * crest + 5 * pulse
                let angle = Angle.degrees(position / Double(Self.count) * 360 - 90).radians
                let direction = CGPoint(x: cos(angle), y: sin(angle))
                var tick = Path()
                tick.move(to: CGPoint(x: center.x + direction.x * innerRadius, y: center.y + direction.y * innerRadius))
                tick.addLine(to: CGPoint(x: center.x + direction.x * (innerRadius + length),
                                         y: center.y + direction.y * (innerRadius + length)))
                let style = StrokeStyle(lineWidth: 2.4, lineCap: .round)
                graphics.stroke(tick, with: .color(.white.opacity((0.2 + 0.45 * glow) * (1 - lit))), style: style)
                // Si te sales del cuadro, lo que ya avanzaste se atenúa hasta que vuelvas.
                graphics.stroke(tick, with: .color(Self.green.opacity(lit * (0.5 + 0.5 * seeing))), style: style)
            }
        }
        .allowsHitTesting(false)
    }
}

private struct Checkmark: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.55))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.36, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        return path
    }
}
