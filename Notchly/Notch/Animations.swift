import SwiftUI

/// Todos los valores de animación viven aquí, para afinarlos en un solo lugar.
/// Punto de partida medido cuadro por cuadro en un video de referencia.
enum NotchAnimation {
    static let hoverSwell = Animation.spring(response: 0.28, dampingFraction: 0.63)
    static let open = Animation.spring(response: 0.39, dampingFraction: 0.72)
    static let close = Animation.spring(response: 0.25, dampingFraction: 1.0)
    static let peek = Animation.spring(response: 0.32, dampingFraction: 0.76)
    static let resize = Animation.spring(response: 0.36, dampingFraction: 0.85)

    /// Al aparecer o irse el volumen, el brillo o la carga, la forma (y su luz) cambia de tamaño sin
    /// pasarse ni rebotar. El icono y el porcentaje se desvanecen mientras tanto.
    static let levelResize = Animation.spring(response: 0.5, dampingFraction: 1.0)
    static let levelContentOut = Animation.easeOut(duration: 0.2)
    /// Lo que había en las alas vuelve cuando la barra bajo el notch ya casi se recogió.
    static let wingsReturn = Animation.easeOut(duration: 0.2).delay(0.2)
    /// Sin light mode, la cápsula y la tarjeta: la forma se estira con un rebote leve.
    static let islandMorph = Animation.spring(response: 0.4, dampingFraction: 0.76)
    static let islandCollapse = Animation.spring(response: 0.36, dampingFraction: 0.9)
    /// Al cambiar de contenido, el viejo se va enseguida y el nuevo entra con la forma casi en su sitio.
    static var islandContent: AnyTransition {
        .asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.16).delay(0.18)),
                    removal: .opacity.animation(.easeOut(duration: 0.08)))
    }
    /// Cuánto se queda la tarjeta de la descarga terminada.
    static let downloadCardHold: Duration = .seconds(3.8)
    /// Cuánto se queda la bienvenida: lo que tarda en escribirse «hello» y un rato para verlo.
    static let welcomeHold: Duration = .seconds(4.4)
    /// Al conectar el cargador, la luz se llena desde la izquierda hasta la carga, sin pasarse.
    static let chargeFill = Animation.spring(response: 0.85, dampingFraction: 1)
    /// Cuánto se queda el aviso de carga a la vista, para que la luz termine de llenarse.
    static let chargeHold: Duration = .seconds(3.2)
    /// Cuánto se queda el aviso de Caps Lock o de copiado.
    static let noticeHold: Duration = .seconds(1.6)
    /// Cuánto se queda el aviso de carga baja o de modo de bajo consumo.
    static let batteryAlertHold: Duration = .seconds(3.5)
    /// Cuánto se queda la tarjeta del límite de uso de un agente (80 %, 90 %, agotado): hay que leerla.
    static let usageCardHold: Duration = .seconds(6.5)
    /// Al conectar el cargador, macOS cambia el brillo solo. Durante este tiempo (segundos) esos
    /// cambios no se muestran, para que no tapen el aviso de carga.
    static let chargeBrightnessQuiet: TimeInterval = 4.5
    /// Cuándo se borra el nivel: con la forma ya recogida, para que el contenido no cambie a la vista.
    static let levelClearDelay: Duration = .milliseconds(550)

    /// Canción nueva: el notch crece hacia abajo con un asentamiento suave y, un instante después,
    /// entra el texto desenfocándose. Al irse, el texto sale primero y la forma se recoge sin rebote.
    static let trackBannerIn = Animation.spring(response: 0.4, dampingFraction: 0.78)
    static let trackBannerTextIn = Animation.easeOut(duration: 0.28)
    static let trackBannerTextInDelay: Duration = .milliseconds(150)
    static let trackBannerTextOut = Animation.easeOut(duration: 0.15)
    static let trackBannerOut = Animation.spring(response: 0.45, dampingFraction: 1.0)
    /// Aviso de un agente con onda: la explosión sale primero y el notch se abre pasado este tiempo.
    static let alertOpenAfterRipple: Duration = .milliseconds(600)

    /// Cuánto se queda a la vista.
    static let trackBannerHold: Duration = .seconds(3)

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
