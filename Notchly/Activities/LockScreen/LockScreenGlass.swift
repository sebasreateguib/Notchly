import AppKit
import QuartzCore
import SwiftUI

/// Cristal que funciona sobre la pantalla bloqueada.
///
/// El cristal de macOS (Liquid Glass o el desenfoque de siempre) toma lo que hay detrás con una
/// `CABackdropLayer`. Normalmente esa capa solo ve las ventanas de la app, y sobre la pantalla
/// bloqueada no ve nada: el cristal sale oscuro. Con `windowServerAware` en `true`, la imagen de
/// atrás la arma el servidor de ventanas, que sí ve la pantalla bloqueada; y con `scale` en 1 la
/// toma a resolución completa. macOS a veces devuelve esas propiedades a su valor anterior, así que
/// se vigilan y se vuelven a poner.
///
/// Son propiedades privadas de Core Animation: una actualización de macOS podría ignorarlas, y
/// entonces el cristal vuelve a salir oscuro (no se rompe nada más).
/// Técnica tomada de Atoll (`LiquidGlassBackground.swift`, GPL-3.0).
///
/// - macOS 26 o más nuevo: Liquid Glass transparente (`NSGlassEffectView`, estilo `.clear`), que
///   refracta y distorsiona lo de atrás.
/// - macOS 14 y 15: el desenfoque del sistema (`NSVisualEffectView`).
struct LockScreenGlass: NSViewRepresentable {
    let cornerRadius: CGFloat
    /// Tinte encima del cristal, para que el texto se lea sobre fondos con mucho detalle.
    var tint: NSColor? = nil
    /// Cómo se ve el cristal (en macOS 26 o más nuevo).
    var look: Look = .liquid
    /// `false` para la vista previa de Ajustes: ahí el cristal solo tiene que ver su propia ventana.
    var seesLockScreen = true

    /// Las variantes internas del cristal que se distinguen entre sí (medidas dibujando las 20 sobre
    /// la misma imagen). Se eligen con `set_variant:`, privado, como en Atoll. Las demás repiten el
    /// esmerilado o no dibujan nada.
    enum Look: Int, CaseIterable, Identifiable {
        /// Refracción fuerte y nítida: lo más parecido al Liquid Glass original.
        case liquid = 11
        /// Casi invisible: el fondo nítido con un borde de vidrio.
        case clear = 15
        /// Esmerilado con la refracción marcada en los bordes.
        case lens = 9
        /// El esmerilado normal del sistema (sin variante).
        case frosted = -1
        /// Lechoso y luminoso.
        case milky = 6
        /// Oscuro, como vidrio ahumado.
        case smoked = 17

        var id: Int { rawValue }

        var name: String {
            switch self {
            case .liquid: "Liquid"
            case .clear: "Clear"
            case .lens: "Lens"
            case .frosted: "Frosted"
            case .milky: "Milky"
            case .smoked: "Smoked"
            }
        }

        var variant: Int? { rawValue >= 0 ? rawValue : nil }
    }

    func makeNSView(context: Context) -> BackdropAwareContainer {
        let container = BackdropAwareContainer()
        let glass: NSView
        if #available(macOS 26.0, *) {
            let view = NSGlassEffectView()
            view.style = .clear
            view.cornerRadius = cornerRadius
            view.tintColor = tint
            Self.apply(look.variant, to: view)
            glass = view
        } else {
            let view = NSVisualEffectView()
            view.material = .hudWindow
            view.blendingMode = .behindWindow
            view.state = .active
            view.wantsLayer = true
            view.layer?.cornerRadius = cornerRadius
            view.layer?.cornerCurve = .continuous
            view.layer?.masksToBounds = true
            glass = view
        }
        glass.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(glass)
        NSLayoutConstraint.activate([
            glass.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            glass.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            glass.topAnchor.constraint(equalTo: container.topAnchor),
            glass.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        container.glassView = glass
        container.seesLockScreen = seesLockScreen
        return container
    }

    func updateNSView(_ container: BackdropAwareContainer, context: Context) {
        if #available(macOS 26.0, *), let glass = container.glassView as? NSGlassEffectView {
            glass.cornerRadius = cornerRadius
            glass.tintColor = tint
            if context.coordinator.look != look {
                context.coordinator.look = look
                Self.apply(look.variant ?? 0, to: glass)
            }
        }
        container.scheduleBackdropSetup()
    }

    func makeCoordinator() -> Coordinator { Coordinator(look: look) }

    /// Recuerda la variante puesta, para no volver a ponerla en cada actualización.
    final class Coordinator {
        var look: Look
        init(look: Look) { self.look = look }
    }

    private typealias VariantSetter = @convention(c) (AnyObject, Selector, Int) -> Void

    /// `set_variant:` es privado y recibe un entero: se llama directo a su implementación.
    private static func apply(_ variant: Int?, to view: NSView) {
        guard let variant else { return }
        let selector = NSSelectorFromString("set_variant:")
        guard let method = class_getInstanceMethod(object_getClass(view), selector) else { return }
        let setter = unsafeBitCast(method_getImplementation(method), to: VariantSetter.self)
        setter(view, selector, variant)
    }

    /// Busca las `CABackdropLayer` del cristal y las deja tomando la imagen del servidor de ventanas.
    final class BackdropAwareContainer: NSView {
        weak var glassView: NSView?
        var seesLockScreen = true

        /// Solo se toca desde el hilo principal (y en `deinit`, cuando ya nadie más la usa).
        nonisolated(unsafe) private var observed: [CALayer] = []
        private var isSetupScheduled = false
        nonisolated private static let windowServerAware = "windowServerAware"
        nonisolated private static let scale = "scale"

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        deinit {
            stopObserving()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            scheduleBackdropSetup()
        }

        override func layout() {
            super.layout()
            scheduleBackdropSetup()
        }

        /// Las capas del cristal aparecen un momento después de agregarlo a la ventana.
        func scheduleBackdropSetup() {
            guard !isSetupScheduled else { return }
            isSetupScheduled = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                guard let self else { return }
                self.isSetupScheduled = false
                self.configureBackdrops()
            }
        }

        private func configureBackdrops() {
            guard seesLockScreen else { return }
            guard let root = glassView?.layer else { return scheduleBackdropSetup() }
            let backdrops = Self.backdropLayers(in: root)
            stopObserving()
            for layer in backdrops {
                layer.setValue(true, forKey: Self.windowServerAware)
                layer.setValue(1.0, forKey: Self.scale)
                layer.addObserver(self, forKeyPath: Self.windowServerAware, options: [.new], context: nil)
                layer.addObserver(self, forKeyPath: Self.scale, options: [.new], context: nil)
            }
            observed = backdrops
        }

        private static func backdropLayers(in layer: CALayer) -> [CALayer] {
            var found = NSStringFromClass(type(of: layer)).contains("CABackdropLayer") ? [layer] : []
            for sublayer in layer.sublayers ?? [] {
                found += backdropLayers(in: sublayer)
            }
            return found
        }

        override func observeValue(forKeyPath keyPath: String?, of object: Any?,
                                   change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?) {
            guard let layer = object as? CALayer else { return }
            switch keyPath {
            case Self.windowServerAware:
                if (change?[.newKey] as? Bool) == false { layer.setValue(true, forKey: Self.windowServerAware) }
            case Self.scale:
                if let value = (change?[.newKey] as? NSNumber)?.doubleValue, value != 1 {
                    layer.setValue(1.0, forKey: Self.scale)
                }
            default:
                super.observeValue(forKeyPath: keyPath, of: object, change: change, context: context)
            }
        }

        nonisolated private func stopObserving() {
            for layer in observed {
                layer.removeObserver(self, forKeyPath: Self.windowServerAware)
                layer.removeObserver(self, forKeyPath: Self.scale)
            }
            observed = []
        }
    }
}
