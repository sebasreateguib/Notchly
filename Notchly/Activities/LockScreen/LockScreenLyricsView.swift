import SwiftUI

/// Columna de letras sincronizadas, al estilo de Apple Music: la línea que suena grande y brillante,
/// las demás atenuadas y difuminadas según su distancia, y la columna se desplaza para que la línea
/// activa quede arriba. Si la letra trae tiempo por palabra, la línea se va iluminando palabra a palabra.
///
/// Va encima de la carátula, a la derecha. No recibe clics (los deja pasar al fondo, que muestra el login de macOS).
struct LockScreenLyricsView: View {
    let lines: [LyricLine]
    let nowPlaying: NowPlaying
    /// Con la pantalla oculta o dormida no hace falta redibujar 30 veces por segundo.
    let isPaused: Bool

    @State private var heights: [Int: CGFloat] = [:]

    /// Se adelanta un poco a la letra: la línea se enciende justo antes de cantarse, como en Apple Music.
    private static let lead: TimeInterval = 0.15
    /// Más allá de esta distancia (en líneas) de la activa no se dibuja nada: no se ven y cuestan.
    private static let visibleDistance = 9

    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: isPaused || !nowPlaying.isPlaying)) { context in
                let time = nowPlaying.elapsed(at: context.date)
                column(size: geo.size, time: time, active: activeIndex(at: time))
            }
        }
    }

    /// La última línea cuyo momento ya llegó (`-1` antes de la primera).
    private func activeIndex(at time: TimeInterval) -> Int {
        var active = -1
        for (index, line) in lines.enumerated() {
            if line.start - Self.lead <= time { active = index } else { break }
        }
        return active
    }

    private func column(size: CGSize, time: TimeInterval, active: Int) -> some View {
        let fontSize = min(max(size.height * 0.042, 26), 46)
        let gap = fontSize * 0.6
        let anchor = size.height * 0.30
        let target = max(active, 0)
        let above = (0..<target).reduce(CGFloat(0)) { $0 + (heights[$1] ?? fontSize * 1.3) + gap }
        let offset = anchor - above
        let measured = heights.count == lines.count

        return VStack(alignment: .leading, spacing: gap) {
            ForEach(lines) { line in
                LyricLineRow(
                    line: line,
                    fontSize: fontSize,
                    distance: line.id - active,
                    // Solo la línea activa recibe el tiempo real: las demás tienen un valor fijo y no se redibujan.
                    time: line.id == active ? time : (line.id < active ? .infinity : -.infinity),
                    maxDistance: Self.visibleDistance
                )
                .background(
                    GeometryReader { proxy in
                        Color.clear.preference(key: LyricHeightsKey.self, value: [line.id: proxy.size.height])
                    }
                )
            }
        }
        .padding(.leading, 24)
        .padding(.trailing, 40)
        .frame(width: size.width, alignment: .leading)
        .frame(height: size.height, alignment: .top)
        .offset(y: offset)
        // Sin animar hasta medir todas las líneas: si no, la primera medición hace saltar la columna.
        .animation(measured ? .smooth(duration: 0.6) : nil, value: offset)
        .onPreferenceChange(LyricHeightsKey.self) { heights = $0 }
        .frame(width: size.width, height: size.height, alignment: .top)
        .clipped()
        // Las líneas se funden arriba y abajo en vez de cortarse en seco.
        .mask {
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black, location: 0.12),
                    .init(color: .black, location: 0.78),
                    .init(color: .clear, location: 0.96),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }
}

private struct LyricHeightsKey: PreferenceKey {
    static let defaultValue: [Int: CGFloat] = [:]
    static func reduce(value: inout [Int: CGFloat], nextValue: () -> [Int: CGFloat]) {
        value.merge(nextValue(), uniquingKeysWith: { $1 })
    }
}

private struct LyricLineRow: View {
    let line: LyricLine
    let fontSize: CGFloat
    /// Líneas de distancia a la activa: negativa si ya se cantó, positiva si falta, 0 si es la activa.
    let distance: Int
    /// Momento de la canción. `.infinity` si la línea ya pasó, `-.infinity` si falta.
    let time: TimeInterval
    let maxDistance: Int

    private var isActive: Bool { distance == 0 }
    private var isVisible: Bool { abs(distance) <= maxDistance }
    private var hasWords: Bool { line.words?.isEmpty == false }

    /// Brillo de la línea sin el relleno por palabra: la activa al máximo (si tiene palabras, tenue y
    /// el relleno la ilumina) y las demás cada vez más tenues con la distancia.
    private var baseOpacity: Double {
        if isActive { return hasWords ? 0.42 : 1 }
        return max(0.14, 0.5 - 0.07 * Double(abs(distance)))
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Text(line.text)
                .foregroundStyle(.white.opacity(baseOpacity))

            if hasWords {
                highlight
                    .opacity(isActive ? 1 : 0)
            }
        }
        .font(.system(size: fontSize, weight: .bold, design: .rounded))
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .blur(radius: isActive || !isVisible ? 0 : min(Double(abs(distance)) * 1.1 + 0.8, 5.5))
        .scaleEffect(isActive ? 1 : 0.95, anchor: .leading)
        .opacity(isVisible ? 1 : 0)
        .animation(.smooth(duration: 0.5), value: distance)
        .shadow(color: .black.opacity(0.35), radius: 8)
    }

    /// El mismo texto en blanco, con cada palabra más o menos iluminada según cuánto se ha cantado.
    private var highlight: some View {
        var result = AttributedString()
        for word in line.words ?? [] {
            let span = max(word.end - word.start, 0.05)
            let progress = min(1, max(0, (time - word.start) / span))
            var piece = AttributedString(word.text)
            piece.foregroundColor = Color.white.opacity(progress)
            result += piece
        }
        return Text(result)
    }
}
