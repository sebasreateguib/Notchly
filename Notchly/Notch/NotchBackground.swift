import SwiftUI

/// Fondo del notch. Cerrado: negro puro, para fundirse con el notch físico.
///
/// Abierto con cristal, como en Droppy (docs/referencias/droppy-animaciones.md):
/// Liquid Glass transparente (`.clear`) con un degradado negro encima que se desvanece hacia abajo.
/// Arriba es negro sólido; abajo se ve lo que hay detrás a través del cristal, nítido, y con la
/// refracción del cristal en los bordes (el texto de atrás se curva en las orillas).
///
/// El cambio se hace con opacidades, así se anima con el mismo spring que la forma.
struct NotchBackground: View {
    let shape: NotchShape
    let glass: Bool

    var body: some View {
        if #available(macOS 26.0, *) {
            ZStack {
                Color.clear
                    .glassEffect(.clear, in: shape)
                    .opacity(glass ? 1 : 0)

                shape
                    .fill(LinearGradient(stops: Style.fadeStops, startPoint: .top, endPoint: .bottom))

                shape
                    .fill(.black)
                    .opacity(glass ? 0 : 1)
            }
        } else {
            // Liquid Glass no existe antes de macOS 26: negro sólido.
            shape.fill(.black)
        }
    }

    /// Medido en el video de Droppy: lo de atrás no se ve hasta ~55 % del alto,
    /// se ve a medias hacia el ~80 % y casi completo abajo.
    enum Style {
        static let fadeStops: [Gradient.Stop] = [
            .init(color: .black, location: 0),
            .init(color: .black, location: 0.55),
            .init(color: .black.opacity(0.5), location: 0.8),
            .init(color: .black.opacity(0), location: 1),
        ]
    }
}
