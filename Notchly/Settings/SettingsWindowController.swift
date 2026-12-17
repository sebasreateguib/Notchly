import AppKit
import SwiftUI

/// La ventana de Ajustes. Es una ventana propia y no la escena `Settings` de SwiftUI porque esa deja
/// su barra de título encima del contenido; aquí el panel se dibuja entero, hasta detrás del semáforo.
/// Adaptada de Codenotch (MIT, © 2026 Vinz): ver ThirdPartyLicenses/Codenotch-MIT.txt.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    static let shared = SettingsWindowController()

    private var window: NSWindow?

    /// Centro del botón de cerrar desde el borde izquierdo, y el paso entre un botón y el siguiente.
    private static let firstLightCentreX: CGFloat = 26
    private static let lightSpacing: CGFloat = 22.5
    private static let collapsedFirstLightCentreX: CGFloat = 18
    private static let collapsedLightSpacing: CGFloat = 18

    /// Abre Ajustes o lo trae al frente. Con `pane`, en esa sección.
    func show(pane: SettingsPane? = nil) {
        let window = self.window ?? makeWindow()
        self.window = window
        if let pane { window.contentView = makeContent(pane) }
        // Si la pantalla donde estaba ya no existe, vuelve al centro.
        if !NSScreen.screens.contains(where: { $0.frame.intersects(window.frame) }) { window.center() }
        // Notchly no tiene icono en el Dock: sin `activate` abriría detrás de la app que estás usando.
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        window.makeFirstResponder(nil)
        layoutTrafficLights(animated: false)
    }

    private func makeWindow() -> NSWindow {
        let window = SettingsWindow(
            contentRect: NSRect(x: 0, y: 0, width: SettingsView.width, height: SettingsView.height),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Notchly Settings"  // para Mission Control; en la ventana no se ve
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        // La forma redondeada la dibuja el contenido (ver `SettingsView.body`).
        window.isOpaque = false
        window.backgroundColor = .clear
        window.appearance = NSAppearance(named: .darkAqua)
        window.hasShadow = true
        window.isReleasedWhenClosed = false
        window.collectionBehavior.insert(.moveToActiveSpace)
        window.delegate = self
        window.contentView = makeContent(.general)
        window.center()
        return window
    }

    private func makeContent(_ pane: SettingsPane) -> NSView {
        NSHostingView(rootView: SettingsView(pane: pane) { [weak self] in
            self?.layoutTrafficLights(animated: true)
        })
    }

    // MARK: - Semáforo

    /// Baja el semáforo al centro de la franja de arriba. AppKit lo devuelve a su lugar en algunos
    /// eventos de la ventana, por eso se repite al ganar o perder el foco.
    private func layoutTrafficLights(animated: Bool) {
        guard let window else { return }
        let buttons = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton]
            .compactMap { window.standardWindowButton($0) }
        guard let container = buttons.first?.superview else { return }
        let collapsed = UserDefaults.standard.bool(forKey: SettingsView.sidebarCollapsedKey)
        let firstX = collapsed ? Self.collapsedFirstLightCentreX : Self.firstLightCentreX
        let spacing = collapsed ? Self.collapsedLightSpacing : Self.lightSpacing

        func place(_ target: (NSButton) -> NSButton) {
            for (index, button) in buttons.enumerated() {
                var frame = button.frame
                frame.origin.x = firstX + CGFloat(index) * spacing - frame.width / 2
                frame.origin.y = container.bounds.height - SettingsView.headerHeight / 2 - frame.height / 2
                target(button).frame = frame
            }
        }

        if animated {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.28
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                place { $0.animator() }
            }
        } else {
            place { $0 }
        }
    }

    func windowDidBecomeKey(_ notification: Notification) { layoutTrafficLights(animated: false) }
    func windowDidResignKey(_ notification: Notification) { layoutTrafficLights(animated: false) }
}

/// ⌘W cierra Ajustes: Notchly no tiene barra de menús propia que lo haga.
private final class SettingsWindow: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if super.performKeyEquivalent(with: event) { return true }
        guard event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
              event.charactersIgnoringModifiers == "w" else { return false }
        performClose(nil)
        return true
    }
}
