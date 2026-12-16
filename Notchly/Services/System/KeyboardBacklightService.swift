import Foundation

/// La luz del teclado de la Mac y sus cambios.
///
/// Usa `KeyboardBrightnessClient`, una clase privada de CoreBrightness (no pide permisos). Igual que
/// con la pantalla, se pregunta 5 veces por segundo. Los cambios que hace macOS solo (atenuarla por
/// inactividad o ajustarla a la luz del ambiente) no cuentan.
/// Si macOS quita la clase, simplemente no hay avisos de la luz del teclado.
@MainActor
final class KeyboardBacklightService {
    /// Cambiaste la luz del teclado (0 a 1). No se llama con la primera lectura.
    var onChange: ((Float) -> Void)?

    private let client: NSObject?
    private let keyboard: UInt64
    private var level: Float?
    private var timer: Timer?

    private typealias Get = @convention(c) (AnyObject, Selector, UInt64) -> Float
    private typealias Check = @convention(c) (AnyObject, Selector, UInt64) -> Bool
    private typealias Set = @convention(c) (AnyObject, Selector, Float, UInt64) -> Bool

    private static let get = NSSelectorFromString("brightnessForKeyboard:")
    private static let set = NSSelectorFromString("setBrightness:forKeyboard:")
    private static let isBuiltIn = NSSelectorFromString("isKeyboardBuiltIn:")
    private static let isDimmed = NSSelectorFromString("isBacklightDimmedOnKeyboard:")
    private static let isSuppressed = NSSelectorFromString("isBacklightSuppressedOnKeyboard:")
    private static let isAutomatic = NSSelectorFromString("isAutoBrightnessEnabledForKeyboard:")

    init() {
        let path = "/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness"
        let ids = NSSelectorFromString("copyKeyboardBacklightIDs")
        guard dlopen(path, RTLD_LAZY) != nil,
              let type = NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type
        else {
            client = nil
            keyboard = 0
            return
        }
        let client = type.init()
        let required = [ids, Self.get, Self.set, Self.isBuiltIn, Self.isDimmed, Self.isSuppressed, Self.isAutomatic]
        guard required.allSatisfy(client.responds(to:)),
              let keyboards = client.perform(ids)?.takeRetainedValue() as? [NSNumber],
              let builtIn = keyboards.map(\.uint64Value).first(where: {
                  unsafeBitCast(client.method(for: Self.isBuiltIn), to: Check.self)(client, Self.isBuiltIn, $0)
              })
        else {
            self.client = nil
            keyboard = 0
            return
        }
        self.client = client
        keyboard = builtIn
    }

    /// La luz ahora (0 a 1); `nil` si esta Mac no la deja leer.
    var current: Float? {
        guard let client else { return nil }
        let value = unsafeBitCast(client.method(for: Self.get), to: Get.self)(client, Self.get, keyboard)
        return value.isFinite ? min(1, max(0, value)) : nil
    }

    /// `false` si macOS no dejó cambiarla.
    @discardableResult
    func set(_ value: Float) -> Bool {
        guard let client else { return false }
        let value = min(1, max(0, value))
        let done = unsafeBitCast(client.method(for: Self.set), to: Set.self)(client, Self.set, value, keyboard)
        if done { level = value }
        return done
    }

    func start() {
        guard client != nil, timer == nil else { return }
        level = current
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
        // Casi siempre sigue igual: lo demás se pregunta al sistema solo si cambió.
        guard let current, current != level else { return }
        // Atenuada por inactividad: se recuerda el nivel de antes, así al volver no avisa.
        guard !check(Self.isDimmed), !check(Self.isSuppressed) else { return }
        defer { level = current }
        guard !check(Self.isAutomatic), let level, abs(current - level) > 0.01 else { return }
        onChange?(current)
    }

    private func check(_ selector: Selector) -> Bool {
        guard let client else { return false }
        return unsafeBitCast(client.method(for: selector), to: Check.self)(client, selector, keyboard)
    }
}
