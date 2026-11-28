import SwiftUI

/// Todos los valores de animación viven aquí, para afinarlos en un solo lugar.
/// Punto de partida medido cuadro por cuadro en un video de Droppy.
enum NotchAnimation {
    static let hoverSwell = Animation.spring(response: 0.28, dampingFraction: 0.63)
    static let open = Animation.spring(response: 0.39, dampingFraction: 0.72)
    static let close = Animation.spring(response: 0.25, dampingFraction: 1.0)
    static let peek = Animation.spring(response: 0.32, dampingFraction: 0.76)
    static let resize = Animation.spring(response: 0.36, dampingFraction: 0.85)

    /// El contenido sale antes de que la forma se mueva…
    static let contentOut = Animation.easeOut(duration: 0.05)
    /// …y entra cuando la forma ya va por el ~85 %.
    static let contentIn = Animation.easeOut(duration: 0.06)
    static let contentInDelay: Duration = .milliseconds(175)

    /// Al cerrar con música: tiempo entre que el notch vuelve a su tamaño y le salen las alas.
    static let peekAfterCloseDelay: Duration = .milliseconds(250)

    /// Del hover swell a la apertura.
    static let hoverOpenDelay: Duration = .milliseconds(250)
    /// Margen de gracia al salir con el cursor, para que no parpadee.
    static let hoverCloseDelay: Duration = .milliseconds(100)

    /// Blur del contenido cuando no está visible.
    static let contentBlur: CGFloat = 8

    /// Cambio de pestaña: el área nueva entra deslizándose y enfocándose, la vieja sale al revés.
    static let tabSwitch = Animation.spring(response: 0.35, dampingFraction: 0.86)
    /// Cuánto se desliza el contenido al cambiar de pestaña.
    static let tabSlide: CGFloat = 36
}
