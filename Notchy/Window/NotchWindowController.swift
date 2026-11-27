import AppKit
import SwiftUI

/// Crea el panel, lo coloca centrado arriba de la pantalla y lo reubica si cambian las pantallas.
@MainActor
final class NotchWindowController {
    /// Tamaño fijo de la ventana: el notch abierto más grande + margen para la sombra.
    /// Incluye la franja que sobresale por encima de la pantalla (NotchGeometry.topOverflow).
    static let windowSize = CGSize(width: 640, height: 260 + NotchGeometry.topOverflow)

    private let model = NotchViewModel()
    private var panel: NotchPanel?
    private var screenObserver: NSObjectProtocol?
    private let space = NotchSpace()

    func tearDown() {
        if let panel { space.remove(panel) }
        space.destroy()
    }

    func show() {
        let panel = NotchPanel(contentRect: NSRect(origin: .zero, size: Self.windowSize))
        let hosting = NSHostingView(rootView: NotchContainerView(model: model))
        hosting.frame = NSRect(origin: .zero, size: Self.windowSize)
        panel.contentView = hosting
        self.panel = panel

        reposition()
        panel.orderFrontRegardless()
        // Fijo sobre el notch físico al cambiar de escritorio (ver NotchSpace).
        space.add(panel)

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.reposition() }
        }
    }

    private func reposition() {
        guard let panel, let screen = Self.preferredScreen() else { return }
        model.notchSize = NotchGeometry.notchSize(on: screen)
        let frame = screen.frame
        panel.setFrameOrigin(NSPoint(
            x: frame.midX - Self.windowSize.width / 2,
            y: frame.maxY - Self.windowSize.height + NotchGeometry.topOverflow
        ))
    }

    /// La pantalla con notch si hay una; si no, la principal.
    private static func preferredScreen() -> NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main
    }
}
