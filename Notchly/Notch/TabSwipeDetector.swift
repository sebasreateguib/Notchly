import AppKit

/// Convierte un deslizamiento lateral de dos dedos en el trackpad en un cambio de pestaña.
///
/// Suma el movimiento de un gesto (de `began` a `ended`) y cambia una sola vez por gesto, cuando
/// pasa el umbral y es claramente más lateral que vertical. La inercia (`momentumPhase`) no cuenta.
/// Si el gesto empieza sobre una vista con scroll propio (la fila del shelf), no hace nada. En el
/// calendario, el gesto desliza la rueda de días en lugar de cambiar de pestaña.
@MainActor
final class TabSwipeDetector {
    /// Puntos de desplazamiento para cambiar de pestaña.
    private static let threshold: CGFloat = 40
    /// Puntos de desplazamiento de los dedos por cada día de la rueda.
    private static let pointsPerDay: CGFloat = 55

    private enum Mode { case tabs, days, blocked }

    private var total = CGSize.zero
    private var mode = Mode.tabs
    private var didSwitch = false

    func handle(_ event: NSEvent, at point: CGPoint, model: NotchViewModel) {
        guard model.state == .open, event.momentumPhase.isEmpty else { return }

        if event.phase.contains(.began) || event.phase.contains(.mayBegin) {
            total = .zero
            didSwitch = false
            if !model.swipeExclusionFrame.contains(point) {
                mode = .tabs
            } else if model.tab == .calendar {
                mode = .days
                model.calendar.beginScrub()
            } else {
                mode = .blocked
            }
        }
        if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
            if mode == .days { model.calendar.endScrub() }
            return
        }
        guard event.phase.contains(.changed) else { return }

        total.width += event.scrollingDeltaX
        total.height += event.scrollingDeltaY
        // Movimiento de los dedos: con "desplazamiento natural" el delta ya sigue a los dedos.
        let fingers = event.isDirectionInvertedFromDevice ? total.width : -total.width
        // Dedos hacia la izquierda: lo siguiente entra desde la derecha (como pasar páginas).
        let direction = fingers < 0 ? 1 : -1

        switch mode {
        case .blocked:
            return
        case .tabs:
            guard !didSwitch, abs(total.width) > Self.threshold, abs(total.width) > 2 * abs(total.height) else { return }
            model.step(direction)
            didSwitch = true
        case .days:
            // Si el gesto es vertical (la lista de eventos), la rueda no se mueve.
            guard abs(total.width) > abs(total.height) else { return }
            if model.calendar.scrub(by: -fingers / Self.pointsPerDay), NotchSettings.haptics {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            }
        }
    }
}
