import AppKit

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

    // Tamaños medidos en Droppy (docs/referencias/droppy-animaciones.md).
    static let hoverGrowth = CGSize(width: 32, height: 4)
    static let openSize = CGSize(width: 334, height: 152)

    // Radios: cerrado se funde con el notch físico, abierto es más redondo.
    static let closedRadii = (top: CGFloat(6), bottom: CGFloat(14))
    static let openRadii = (top: CGFloat(19), bottom: CGFloat(24))
}
