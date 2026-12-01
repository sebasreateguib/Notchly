import SwiftUI

/// Fondo del notch. Cerrado: negro puro, para fundirse con el notch físico.
///
/// Abierto con cristal, como la referencia "Liquid Glass. Clear and clean.":
/// el Liquid Glass que más refracta (la variante "Liquid", ver LockScreenGlass), con negro sólido
/// solo arriba, donde está el notch físico, que se desvanece hacia la mitad. Abajo se ve lo que hay
/// detrás, nítido, curvado en las orillas y con el filo de colores del cristal.
///
/// El cambio se hace con opacidades, así se anima con el mismo spring que la forma.
struct NotchBackground: View {
    let shape: NotchShape
    let glass: Bool
    /// El notch está crecido con el volumen o una luz: es mucho más bajo, el negro termina antes.
    var isCompact = false
    /// El estilo del cristal, elegido en Ajustes → General.
    @AppStorage(NotchSettings.notchGlassKey) private var glassLook = NotchSettings.notchGlassDefault

    var body: some View {
        if #available(macOS 26.0, *) {
            ZStack {
                // La forma del notch la recorta el contenedor (NotchContainerView): aquí basta el radio
                // de abajo. Las esquinas de arriba quedan bajo el negro.
                // El notch vive en un Space privado por encima de todo (NotchSpace): desde ahí el cristal
                // normal no ve lo de atrás y no lo deforma. Como en la pantalla bloqueada, la imagen de
                // atrás la toma el servidor de ventanas.
                LockScreenGlass(cornerRadius: isCompact ? NotchGeometry.systemHUDRadii.bottom
                                    : NotchGeometry.openRadii.bottom,
                                look: LockScreenGlass.Look(rawValue: glassLook) ?? .liquid, seesLockScreen: true)
                    .id(glassLook)  // un cristal nuevo por estilo: algunas variantes no cambian en vivo
                    .opacity(glass ? 1 : 0)

                shape
                    .fill(LinearGradient(stops: isCompact ? Style.compactFadeStops : Style.fadeStops,
                                         startPoint: .top, endPoint: .bottom))

                shape
                    .fill(.black)
                    .opacity(glass ? 0 : 1)
            }
        } else {
            // Liquid Glass no existe antes de macOS 26: negro sólido.
            shape.fill(.black)
        }
    }

    /// Negro sólido hasta casi la mitad del alto, para que se lea el texto de arriba (los mensajes
    /// del agente, el título de la canción); a medias hacia el ~66 % y transparente desde el ~85 %:
    /// el cristal queda en la parte de abajo.
    enum Style {
        static let fadeStops: [Gradient.Stop] = [
            .init(color: .black, location: 0),
            .init(color: .black, location: 0.48),
            .init(color: .black.opacity(0.55), location: 0.66),
            .init(color: .black.opacity(0), location: 0.85),
        ]
        /// Con la barra del volumen: negro solo donde está el notch físico y cristal donde va la barra.
        static let compactFadeStops: [Gradient.Stop] = [
            .init(color: .black, location: 0),
            .init(color: .black, location: 0.3),
            .init(color: .black.opacity(0.5), location: 0.52),
            .init(color: .black.opacity(0), location: 0.75),
        ]
    }
}
