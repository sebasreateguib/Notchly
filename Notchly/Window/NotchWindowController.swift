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
    private let fileDrag = FileDragDetector()
    private var clearShelfObserver: NSObjectProtocol?

    init(music: MusicService, calendar: CalendarService) {
        model = NotchViewModel(music: music, calendar: calendar, shelf: ShelfStore())
    }

    func tearDown() {
        fileDrag.stop()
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

        startFileDragDetection()
        clearShelfObserver = NotificationCenter.default.addObserver(
            forName: NotchSettings.clearShelfNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.model.shelf.removeAll() }
        }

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

    /// Arrastrar un archivo cerca del notch lo abre en el shelf (ver FileDragDetector).
    private func startFileDragDetection() {
        fileDrag.zone = { [weak self] in
            guard let self, let screen = self.panel?.screen ?? NSScreen.main else { return .null }
            // El notch físico con un margen, para que sea fácil apuntarle con un archivo en la mano.
            let notch = self.model.notchSize
            let margin = CGSize(width: 60, height: 30)
            return CGRect(x: screen.frame.midX - notch.width / 2 - margin.width,
                          y: screen.frame.maxY - notch.height - margin.height,
                          width: notch.width + 2 * margin.width,
                          height: notch.height + margin.height)
        }
        fileDrag.isDraggingFromShelf = { [weak self] in self?.model.shelf.isDraggingOut ?? false }
        fileDrag.onEnterZone = { [weak self] in self?.model.fileDragEnteredNotch() }
        fileDrag.onDragEnded = { [weak self] in self?.model.fileDragEnded() }
        fileDrag.onMouseUp = { [weak self] in self?.model.shelf.isDraggingOut = false }
        fileDrag.start()
    }
}
