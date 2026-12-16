import AppKit
import SwiftUI

/// Ventana transparente, fija y siempre encima de la barra de menú.
/// Nunca se anima su frame: lo que se anima es la forma de SwiftUI que vive adentro.
/// Los píxeles transparentes dejan pasar los clics a las apps de abajo.
final class NotchPanel: NSPanel {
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
        level = .mainMenu + 3
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        appearance = NSAppearance(named: .darkAqua)
    }

    // Deja que la ventana sobresalga por encima de la pantalla (ver NotchGeometry.topOverflow).
    // Sin esto, macOS la empuja hacia abajo para que quede entera dentro de la pantalla.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    /// Recibe cada scroll del trackpad (para cambiar de pestaña deslizando). El evento igual sigue
    /// su camino normal, así las vistas con scroll propio (la rueda de días) siguen funcionando.
    var onScroll: ((NSEvent) -> Void)?

    override func sendEvent(_ event: NSEvent) {
        if event.type == .scrollWheel { onScroll?(event) }
        super.sendEvent(event)
    }

    /// Escribiendo una respuesta en el notch («Something else…»): solo entonces el panel toma el
    /// teclado. Es un panel que no activa la app, así que la app de abajo sigue al frente.
    var acceptsKeyboard = false {
        didSet {
            guard acceptsKeyboard != oldValue else { return }
            if acceptsKeyboard { makeKey() } else if isKeyWindow { resignKey() }
        }
    }

    // Fuera de eso, nunca roba el foco a la app que estás usando.
    override var canBecomeKey: Bool { acceptsKeyboard }

    /// Perdió el teclado (hiciste clic en otra app, por ejemplo).
    var onResignKey: (() -> Void)?

    override func resignKey() {
        super.resignKey()
        onResignKey?()
    }
    override var canBecomeMain: Bool { false }
}

/// El contenido de una ventana cuyo tamaño lo pone Notchly: la vista de SwiftUI va adentro y lo llena.
///
/// Si la vista de SwiftUI es directamente el `contentView`, también puede cambiar el tamaño de la ventana.
/// Al volver de un monitor externo a la pantalla de la Mac, eso entraba en un bucle (la ventana crecía en
/// cada paso la diferencia entre las dos pantallas) hasta que AppKit lanzaba una excepción y cerraba la app.
final class FixedSizeHost<Content: View>: NSView {
    let hosting: NSHostingView<Content>

    init(size: CGSize = .zero, rootView: Content) {
        hosting = NSHostingView(rootView: rootView)
        hosting.sizingOptions = []
        super.init(frame: NSRect(origin: .zero, size: size))
        hosting.frame = bounds
        addSubview(hosting)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) no se usa") }

    override func resizeSubviews(withOldSize oldSize: NSSize) {
        hosting.frame = bounds
    }

    /// Donde SwiftUI no tiene nada que tocar, el contenedor tampoco recibe el clic.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === self ? nil : hit
    }
}
