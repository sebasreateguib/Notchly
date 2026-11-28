import AppKit

/// Convierte un deslizamiento lateral de dos dedos en el trackpad en un cambio de pestaña.
///
/// Suma el movimiento de un gesto (de `began` a `ended`) y cambia una sola vez por gesto, cuando
/// pasa el umbral y es claramente más lateral que vertical. La inercia (`momentumPhase`) no cuenta.
/// Si el gesto empieza sobre una vista con scroll propio (la rueda de días), no hace nada.
@MainActor
final class TabSwipeDetector {
    /// Puntos de desplazamiento para cambiar de pestaña.
    private static let threshold: CGFloat = 40

    private var total = CGSize.zero
    private var isBlocked = false
    private var didSwitch = false

    func handle(_ event: NSEvent, at point: CGPoint, model: NotchViewModel) {
        guard model.state == .open, event.momentumPhase.isEmpty else { return }

        if event.phase.contains(.began) || event.phase.contains(.mayBegin) {
            total = .zero
            didSwitch = false
            isBlocked = model.swipeExclusionFrame.contains(point)
        }
        guard event.phase.contains(.changed), !isBlocked, !didSwitch else { return }

        total.width += event.scrollingDeltaX
        total.height += event.scrollingDeltaY
        guard abs(total.width) > Self.threshold, abs(total.width) > 2 * abs(total.height) else { return }

        // Movimiento de los dedos: con "desplazamiento natural" el delta ya sigue a los dedos.
        let fingers = event.isDirectionInvertedFromDevice ? total.width : -total.width
        // Dedos hacia la izquierda: la siguiente pestaña entra desde la derecha (como pasar páginas).
        model.step(fingers < 0 ? 1 : -1)
        didSwitch = true
    }
}
