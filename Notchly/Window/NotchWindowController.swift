import AppKit
import SwiftUI

/// Crea el panel, lo coloca centrado arriba de la pantalla y lo reubica si cambian las pantallas.
@MainActor
final class NotchWindowController {
    /// Tamaño fijo de la ventana: el notch abierto más grande + margen para la sombra.
    /// Incluye la franja que sobresale por encima de la pantalla (NotchGeometry.topOverflow).
    static let windowSize = CGSize(width: 640, height: 260 + NotchGeometry.topOverflow)

    private let model: NotchViewModel
    private var panel: NotchPanel?
    private var screenObserver: NSObjectProtocol?
    private let space = NotchSpace()
    private let swipe = TabSwipeDetector()

    init(music: MusicService, calendar: CalendarService) {
        model = NotchViewModel(music: music, calendar: calendar)
    }

    func tearDown() {
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        screenObserver = nil
        if let panel { space.remove(panel) }
        space.destroy()
    }

    /// Oculta o vuelve a mostrar el panel del notch (p. ej. mientras el overlay de pantalla bloqueada está activo).
    func setHidden(_ hidden: Bool) {
        guard let panel else { return }
        if hidden {
            space.remove(panel)
            panel.orderOut(nil)
        } else {
            reposition()
            panel.orderFrontRegardless()
            space.add(panel)
        }
    }

    func show() {
        let panel = NotchPanel(contentRect: NSRect(origin: .zero, size: Self.windowSize))
        let hosting = NSHostingView(rootView: NotchContainerView(model: model))
        hosting.frame = NSRect(origin: .zero, size: Self.windowSize)
        panel.contentView = hosting
        panel.onScroll = { [weak self, weak hosting] event in
            guard let self, let hosting else { return }
            // AppKit mide desde abajo; SwiftUI (.global), desde arriba.
            let point = event.locationInWindow
            self.swipe.handle(event, at: CGPoint(x: point.x, y: hosting.bounds.height - point.y), model: self.model)
        }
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
