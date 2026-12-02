import SwiftUI

/// Con light mode, lo que dice un aviso de un instante: un icono a la izquierda y una palabra a la
/// derecha, en alas tan angostas como las del volumen. Está hecho de la misma luz que recorre el
/// contorno (NoticeLight): blanco azulado con halo, sin más color, y cada lado se enciende justo
/// cuando el destello pasa por él, no con un fundido aparte.
struct NoticeWings: View {
    let level: NotchLevel
    let wingWidth: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            leading
                .frame(width: wingWidth)
            Spacer(minLength: 0)
            Text(word)
                .font(.system(size: 11, weight: .light))
                .tracking(0.7)
                .foregroundStyle(Glow.ink)
                .lineLimit(1)
                .fixedSize()
                .lit(at: timing.right, strength: strength)
                .frame(width: wingWidth)
                // Un poco hacia adentro, para que no quede pegada a la esquina.
                .offset(x: -3)
        }
    }

    @ViewBuilder
    private var leading: some View {
        if let image = level.image {
            // Una imagen copiada o pegada: su miniatura en lugar del icono, con un filo de luz.
            ArtworkView(image: image, cornerRadius: 4)
                .frame(width: 20, height: 20)
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Glow.mid.opacity(0.55), lineWidth: 0.6))
                .lit(at: timing.left, strength: strength)
        } else if level.kind == .capsLock {
            Text("AB")
                .font(.system(size: 12, weight: .regular, design: .rounded))
                .tracking(0.6)
                .foregroundStyle(Glow.ink)
                .lit(at: timing.left, strength: strength)
        } else {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .light))
                .foregroundStyle(Glow.ink)
                .lit(at: timing.left, strength: strength)
        }
    }

    private var symbol: String {
        switch level.kind {
        case .copiedText, .copiedImage: "square.on.square"
        case .pasted: "arrow.right.doc.on.clipboard"
        case .shiftKey: "shift"
        default: "speaker.slash"
        }
    }

    private var word: String {
        switch level.kind {
        case .capsLock: level.value > 0 ? "On" : "Off"
        case .copiedText, .copiedImage: "Copied"
        case .pasted: "Pasted"
        case .shiftKey: "Shift"
        default: "Muted"
        }
    }

    // MARK: - Cuándo se enciende cada lado

    /// El segundo, desde que aparece el aviso, en que el destello de NoticeGlowView pasa por cada ala.
    private var timing: (left: Double, right: Double) {
        switch level.kind {
        // El destello va de izquierda a derecha y vuelve.
        case .copiedText, .copiedImage: (0.2, 0.42)
        // Al revés: empieza por la derecha.
        case .pasted: (0.42, 0.2)
        // Nace en el centro de abajo y llega a las dos esquinas a la vez.
        case .shiftKey: (0.32, 0.32)
        // Todo el contorno destella a la vez; encendido, el segundo destello es el fuerte.
        case .capsLock: level.value > 0 ? (0.05, 0.05) : (0.06, 0.06)
        default: (0.1, 0.1)
        }
    }

    /// Qué tan fuerte brilla. Caps Lock apagado casi no: el estado lo da la intensidad, no un color.
    private var strength: Double {
        level.kind == .capsLock && level.value <= 0 ? 0.4 : 1
    }
}

/// Los tonos de la luz del contorno.
private enum Glow {
    static let halo = Color(red: 0.22, green: 0.5, blue: 1)
    static let mid = Color(red: 0.55, green: 0.9, blue: 1)
    /// Blanco con un velo azul: lo que se lee, como el centro de un tubo de neón.
    static let ink = Color(red: 0.9, green: 0.97, blue: 1)
}

private extension View {
    /// Apagado hasta `delay`: ahí se enciende de golpe (con halo) y se asienta en un brillo menor.
    func lit(at delay: Double, strength: Double) -> some View {
        modifier(LitModifier(delay: delay, strength: strength))
    }
}

private struct LitModifier: ViewModifier {
    let delay: Double
    let strength: Double

    /// 0 apagado, 1 el pico del encendido; reposa en `rest`.
    @State private var heat = 0.0
    private let rest = 0.62

    func body(content: Content) -> some View {
        content
            .opacity(min(1, heat * 1.6) * (0.45 + 0.55 * strength))
            .blur(radius: (1 - min(1, heat * 2)) * 5)
            .shadow(color: Glow.mid.opacity(0.9 * heat * strength), radius: 2 + 4 * heat)
            .shadow(color: Glow.halo.opacity(0.8 * heat * strength), radius: 5 + 7 * heat)
            .task {
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.12)) { heat = 1 }
                try? await Task.sleep(for: .milliseconds(130))
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 0.55)) { heat = rest }
            }
    }
}
