import SwiftUI

/// El volumen, el brillo y la luz del teclado sin light mode: como el aviso de macOS, el icono y una
/// barra de 16 segmentos, en la parte que le crece al notch hacia abajo.
struct NotchSystemHUDView: View {
    let level: NotchLevel

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: level.symbol)
                .font(.system(size: 21, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
                .contentTransition(.symbolEffect(.replace))
                // Ancho fijo: la barra no se mueve cuando el icono gana o pierde ondas.
                .frame(width: 32, alignment: .leading)
            SegmentedLevelBar(fraction: level.fraction)
                .frame(height: 5)
        }
        // Sobre el cristal se ve lo de atrás: la sombra los despega.
        .shadow(color: .black.opacity(0.4), radius: 2, y: 0.5)
        .padding(.horizontal, 22)
        .animation(.smooth(duration: 0.15), value: level)
    }
}

/// La barra de macOS. Con los pasos finos (⌥⇧), un segmento puede quedar a medias.
private struct SegmentedLevelBar: View {
    let fraction: Double

    private static let count = 16

    var body: some View {
        HStack(spacing: 1.5) {
            ForEach(0..<Self.count, id: \.self) { index in
                let fill = min(1, max(0, fraction * Double(Self.count) - Double(index)))
                Rectangle()
                    .fill(.white.opacity(0.2))
                    .overlay(alignment: .leading) {
                        GeometryReader { proxy in
                            Rectangle()
                                .fill(.white.opacity(0.8))
                                .frame(width: proxy.size.width * fill)
                        }
                    }
            }
        }
        .clipShape(Capsule())
    }
}
