import AppKit

/// Ventana a pantalla completa que vive en el Space de Lock Screen (nivel 400).
/// No toma foco de teclado (`canBecomeKey = false`) para que Touch ID y el campo de contraseña
/// real de macOS sigan recibiendo entrada sin interferencias.
final class LockScreenPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        isReleasedWhenClosed = false
        acceptsMouseMovedEvents = true
        animationBehavior = .none
        level = .screenSaver
        // Sin `.canJoinAllSpaces`: la ventana vive solo en el Space de la pantalla bloqueada
        // (ver NotchSpace.moveExclusively); si se uniera a los escritorios, se vería achicada
        // en la animación de bloqueo.
        collectionBehavior = [.stationary, .fullScreenAuxiliary, .ignoresCycle]
        appearance = NSAppearance(named: .darkAqua)
    }

    // Permite cubrir toda la pantalla, incluida la zona de la barra de menú y el notch.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    /// Cuándo llegó el último clic a este panel (`systemUptime`, igual que `NSEvent.timestamp`).
    /// `LockScreenWindowController` lo compara con el último clic del sistema: si hubo un clic
    /// que no llegó aquí, el panel no está recibiendo clics y hay que quitarlo para ver el login.
    private(set) var lastMouseDownUptime: TimeInterval = 0

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown || event.type == .rightMouseDown {
            lastMouseDownUptime = event.timestamp
        }
        super.sendEvent(event)
    }

    // Nunca roba el foco del teclado al loginwindow de macOS.
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
