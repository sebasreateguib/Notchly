import CoreGraphics
import Foundation

/// El brillo de la pantalla principal y sus cambios.
///
/// macOS no avisa cuando cambia el brillo, así que se pregunta 5 veces por segundo con
/// `DisplayServicesGetBrightness`, una función privada de macOS (no pide permisos). Así se nota
/// cualquier cambio: las teclas, el Centro de control o el brillo automático.
/// Si macOS quita la función, simplemente no hay avisos de brillo.
@MainActor
final class BrightnessService {
    /// El brillo cambió (0 a 1). No se llama con la primera lectura.
    var onChange: ((Float) -> Void)?

    private typealias GetBrightness = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private let getBrightness: GetBrightness?
    private typealias SetBrightness = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private let setBrightness: SetBrightness?
    private var level: Float?
    private var timer: Timer?

    init() {
        let path = "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices"
        if let handle = dlopen(path, RTLD_LAZY), let symbol = dlsym(handle, "DisplayServicesGetBrightness") {
            getBrightness = unsafeBitCast(symbol, to: GetBrightness.self)
            setBrightness = dlsym(handle, "DisplayServicesSetBrightness")
                .map { unsafeBitCast($0, to: SetBrightness.self) }
        } else {
            getBrightness = nil
            setBrightness = nil
        }
    }

    /// El brillo ahora (0 a 1); `nil` si la pantalla principal no lo deja leer (un monitor externo).
    var current: Float? { read() }

    /// `false` si macOS no dejó cambiarlo.
    @discardableResult
    func set(_ value: Float) -> Bool {
        let value = min(1, max(0, value))
        guard let setBrightness, setBrightness(CGMainDisplayID(), value) == 0 else { return false }
        level = value
        return true
    }

    func start() {
        guard getBrightness != nil, timer == nil else { return }
        level = read()
        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func poll() {
        guard let current = read() else { return }
        defer { level = current }
        // Los cambios muy chicos son ruido del brillo automático: no cuentan.
        guard let level, abs(current - level) > 0.004 else { return }
        onChange?(current)
    }

    private func read() -> Float? {
        guard let getBrightness else { return nil }
        var value: Float = 0
        guard getBrightness(CGMainDisplayID(), &value) == 0 else { return nil }
        return min(1, max(0, value))
    }
}
