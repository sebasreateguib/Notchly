import CoreText
import SwiftUI

// La bienvenida al abrir la app: el notch crece en una tarjeta, una luz le recorre el contorno
// (con light mode; ver `NoticeGlowView`) y «hello» se escribe de izquierda a derecha, en caligrafía y con
// un degradado pastel. Va en los dos modos.

/// La letra del saludo: Playwrite US Trad (SIL Open Font License; ver ThirdPartyLicenses). Va dentro de la
/// app, en assets/fonts, y se registra la primera vez que se usa.
enum WelcomeFont {
    private static let registered: Bool = {
        guard let url = Bundle.main.url(forResource: "PlaywriteUSTrad", withExtension: "ttf",
                                        subdirectory: "assets/fonts") else { return false }
        return CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    }()

    static func hello(size: CGFloat) -> Font {
        _ = registered
        return .custom("PlaywriteUSTrad-Regular", size: size)
    }
}

/// La máscara que va descubriendo el texto de izquierda a derecha, con un borde suave. `progress` va de
/// -0,14 (nada) a 1 (todo). Es animable: SwiftUI la dibuja con cada valor intermedio.
private struct WipeMask: View, Animatable {
    var progress: Double

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let solid = min(1, max(0, progress))
        let soft = min(1, max(0, progress + 0.14))
        LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: solid),
                               .init(color: .clear, location: soft), .init(color: .clear, location: 1)],
                       startPoint: .leading, endPoint: .trailing)
    }
}

/// La tarjeta: «hello» en caligrafía, que se descubre de izquierda a derecha.
struct WelcomeCardView: View {
    @State private var progress: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// `progress` solo se cambia para vistas previas; en la app siempre arranca vacío.
    init(progress: Double = -0.14) { _progress = State(initialValue: progress) }

    private static let ink = LinearGradient(
        colors: [Color(red: 0.56, green: 0.75, blue: 1), Color(red: 0.71, green: 0.64, blue: 1),
                 Color(red: 0.96, green: 0.65, blue: 0.81)],
        startPoint: .leading, endPoint: .trailing)

    var body: some View {
        Text("hello")
            .font(WelcomeFont.hello(size: 46))
            .foregroundStyle(Self.ink)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .mask { WipeMask(progress: progress) }
            .shadow(color: Color(red: 0.59, green: 0.55, blue: 1).opacity(0.4), radius: 10)
            .task {
                if reduceMotion {
                    progress = 1
                    return
                }
                // La tarjeta ya casi terminó de crecer, y el destello del contorno va por el costado.
                try? await Task.sleep(for: .milliseconds(650))
                withAnimation(.timingCurve(0.55, 0.05, 0.4, 1, duration: 2.1)) { progress = 1 }
            }
    }
}
