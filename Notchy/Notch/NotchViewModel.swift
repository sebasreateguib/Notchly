import SwiftUI

enum NotchState {
    case closed
    case open
}

/// Estado del notch y la coreografía de abrir y cerrar:
/// el contenido sale antes de que la forma se mueva y entra cuando ya casi llegó.
@MainActor
@Observable
final class NotchViewModel {
    var notchSize = CGSize(width: 185, height: 32)
    private(set) var state: NotchState = .closed
    private(set) var isHovering = false
    private(set) var isContentVisible = false

    private var pending: Task<Void, Never>?

    /// Tamaño del cuerpo (sin contar las orejas de arriba).
    var bodySize: CGSize {
        switch state {
        case .open:
            return NotchGeometry.openSize
        case .closed:
            let growth = isHovering ? NotchGeometry.hoverGrowth : .zero
            return CGSize(width: notchSize.width + growth.width,
                          height: notchSize.height + growth.height)
        }
    }

    var radii: (top: CGFloat, bottom: CGFloat) {
        state == .open ? NotchGeometry.openRadii : NotchGeometry.closedRadii
    }

    func hoverChanged(_ hovering: Bool) {
        pending?.cancel()
        if hovering {
            withAnimation(NotchAnimation.hoverSwell) { isHovering = true }
            guard state == .closed else { return }
            pending = Task {
                try? await Task.sleep(for: NotchAnimation.hoverOpenDelay)
                guard !Task.isCancelled else { return }
                await open()
            }
        } else {
            pending = Task {
                try? await Task.sleep(for: NotchAnimation.hoverCloseDelay)
                guard !Task.isCancelled else { return }
                await close()
            }
        }
    }

    func open() async {
        guard state == .closed else { return }
        withAnimation(NotchAnimation.open) { state = .open }
        try? await Task.sleep(for: NotchAnimation.contentInDelay)
        guard !Task.isCancelled, state == .open else { return }
        withAnimation(NotchAnimation.contentIn) { isContentVisible = true }
    }

    func close() async {
        withAnimation(NotchAnimation.contentOut) { isContentVisible = false }
        try? await Task.sleep(for: .milliseconds(40))
        guard !Task.isCancelled else { return }
        withAnimation(NotchAnimation.close) {
            state = .closed
            isHovering = false
        }
    }
}
