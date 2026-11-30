import AppKit
import SwiftUI

enum NotchGeometry {
    /// Tamaño del notch físico. En pantallas sin notch, una barra simulada del alto de la barra de menú.
    @MainActor
    static func notchSize(on screen: NSScreen) -> CGSize {
        let height = screen.safeAreaInsets.top > 0
            ? screen.safeAreaInsets.top
            : screen.frame.maxY - screen.visibleFrame.maxY

        if let left = screen.auxiliaryTopLeftArea?.width,
           let right = screen.auxiliaryTopRightArea?.width {
            return CGSize(width: screen.frame.width - left - right, height: height)
        }
        return CGSize(width: 185, height: max(height, 24))
    }

    /// Cuánto sobresale la ventana por encima del borde de la pantalla, con una franja negra.
    /// Evita que se vea una línea entre el borde y el notch: con Liquid Glass, la forma queda corrida
    /// ~0.5 pt hacia abajo durante ~250 ms después de abrir (medido en referencias/videos/bug-despega.mov).
    static let topOverflow: CGFloat = 4
    /// Cuánto se superpone esa franja con la forma.
    static let topSeam: CGFloat = 2

    // Tamaños medidos en un video de referencia.
    static let hoverGrowth = CGSize(width: 32, height: 4)
    /// Ancho de cada ala del `peek`. Con 30 pt (en vez de ~40) queda más compacto, como boring.notch.
    static let peekWingWidth: CGFloat = 30
    /// Más anchas mientras se muestra el volumen o el brillo: ahí van el icono y el porcentaje.
    static let levelWingWidth: CGFloat = 52
    /// Altura de la fila de «♪ Título — Artista» que cuelga bajo las alas al cambiar de canción.
    static let trackBannerHeight: CGFloat = 26
    /// Ancho extra del cuerpo mientras se ve esa fila, para que el título respire.
    static let trackBannerExtraWidth: CGFloat = 36
    /// Margen alrededor del contenido abierto.
    static let openPadding = EdgeInsets(top: 10, leading: 22, bottom: 20, trailing: 22)

    /// Ancho del reproductor abierto (carátula + columna de texto).
    @MainActor
    static var playerWidth: CGFloat {
        MusicPlayerView.artworkSize + MusicPlayerView.columnSpacing + MusicPlayerView.columnWidth
    }
    /// Notch abierto: el contenido empieza debajo del notch físico. Todas las áreas (música,
    /// calendario) usan el mismo tamaño, así cambiar de pestaña no hace saltar la forma.
    @MainActor
    static func openSize(notchHeight: CGFloat) -> CGSize {
        let width: CGFloat = openPadding.leading + playerWidth + openPadding.trailing
        let height: CGFloat = notchHeight + openPadding.top + MusicPlayerView.artworkSize + openPadding.bottom
        return CGSize(width: width, height: height)
    }

    // Radios: cerrado se funde con el notch físico, abierto es más redondo.
    static let closedRadii = (top: CGFloat(6), bottom: CGFloat(14))
    static let openRadii = (top: CGFloat(19), bottom: CGFloat(24))
}
