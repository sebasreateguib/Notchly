import AppKit
@preconcurrency import CoreFoundation
@preconcurrency import CoreGraphics

/// Las teclas de volumen y de luz de la fila de arriba del teclado.
enum MediaKey {
    case volumeUp, volumeDown, mute
    case brightnessUp, brightnessDown
    case keyboardUp, keyboardDown, keyboardToggle
}

struct MediaKeyPress {
    let key: MediaKey
    /// `false` al soltar la tecla.
    let isDown: Bool
    /// La tecla está apretada y se repite.
    let isRepeat: Bool
    let modifiers: NSEvent.ModifierFlags
}

/// Atrapa las teclas de volumen y de brillo antes que macOS, para que no salga su aviso. A diferencia
/// de `KeyEventTap`, puede quedarse con la tecla, y por eso necesita el permiso de Accesibilidad.
///
/// Corre en un hilo propio: el resto de las teclas pasa sin tocar el hilo principal. Solo por las de
/// volumen y brillo se le pregunta (esperando la respuesta) si Notchly se queda con ellas.
final class MediaKeyInterceptor: @unchecked Sendable {
    /// `true`: Notchly se encargó de la tecla y macOS no la ve.
    typealias Handler = @MainActor @Sendable (MediaKeyPress) -> Bool

    static var hasAccess: Bool { AXIsProcessTrusted() }

    private let handler: Handler
    private let lock = NSLock()
    private var tap: CFMachPort?
    private var runLoop: CFRunLoop?

    /// `NX_SYSDEFINED`: así llegan las teclas de volumen y brillo.
    private static let systemDefined: UInt32 = 14
    /// El subtipo de esos eventos que es una tecla especial.
    private static let specialKeySubtype: Int16 = 8
    /// Algunos teclados mandan el brillo como teclas comunes.
    private static let brightnessKeyCodes: [Int64: MediaKey] = [144: .brightnessUp, 145: .brightnessDown]
    /// Los códigos `NX_KEYTYPE_*`.
    private static let specialKeys: [Int: MediaKey] = [
        0: .volumeUp, 1: .volumeDown, 7: .mute,
        2: .brightnessUp, 3: .brightnessDown,
        21: .keyboardUp, 22: .keyboardDown, 23: .keyboardToggle,
    ]

    init(handler: @escaping Handler) {
        self.handler = handler
    }

    deinit { stop() }

    var isRunning: Bool {
        lock.lock()
        defer { lock.unlock() }
        return tap != nil
    }

    /// `false` si falta el permiso de Accesibilidad.
    @discardableResult
    func start() -> Bool {
        guard !isRunning else { return true }
        guard Self.hasAccess else { return false }
        let mask = [Self.systemDefined, CGEventType.keyDown.rawValue, CGEventType.keyUp.rawValue]
            .reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1) }
        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            guard let userInfo else { return Unmanaged.passUnretained(event) }
            let owner = Unmanaged<MediaKeyInterceptor>.fromOpaque(userInfo).takeUnretainedValue()
            return owner.consumes(type, event) ? nil : Unmanaged.passUnretained(event)
        }
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask, callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ), let source = CFMachPortCreateRunLoopSource(nil, port, 0) else { return false }

        lock.lock()
        tap = port
        lock.unlock()

        let ready = DispatchSemaphore(value: 0)
        let thread = Thread { [weak self] in
            let loop = CFRunLoopGetCurrent()
            self?.lock.lock()
            self?.runLoop = loop
            self?.lock.unlock()
            CFRunLoopAddSource(loop, source, .commonModes)
            CGEvent.tapEnable(tap: port, enable: true)
            ready.signal()
            CFRunLoopRun()
        }
        thread.name = "com.notchly.mediakeys"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
        return true
    }

    func stop() {
        lock.lock()
        let port = tap
        let loop = runLoop
        tap = nil
        runLoop = nil
        lock.unlock()
        if let port {
            CGEvent.tapEnable(tap: port, enable: false)
            CFMachPortInvalidate(port)
        }
        if let loop { CFRunLoopStop(loop) }
    }

    private func consumes(_ type: CGEventType, _ event: CGEvent) -> Bool {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            lock.lock()
            let port = tap
            lock.unlock()
            // Sin el permiso no se vuelve a prender: una escucha así puede trabar el teclado.
            if let port, Self.hasAccess { CGEvent.tapEnable(tap: port, enable: true) }
            return false
        case .keyDown, .keyUp:
            guard let key = Self.brightnessKeyCodes[event.getIntegerValueField(.keyboardEventKeycode)] else {
                return false
            }
            let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            let flags = NSEvent.ModifierFlags(rawValue: UInt(event.flags.rawValue))
            return ask(MediaKeyPress(key: key, isDown: type == .keyDown, isRepeat: isRepeat, modifiers: flags))
        default:
            guard type.rawValue == Self.systemDefined, let press = Self.specialKeyPress(event) else { return false }
            return ask(press)
        }
    }

    private static func specialKeyPress(_ event: CGEvent) -> MediaKeyPress? {
        // NSEvent se arma en el hilo principal: AppKit no promete que funcione en otro.
        DispatchQueue.main.sync {
            guard let event = NSEvent(cgEvent: event), event.subtype.rawValue == specialKeySubtype else { return nil }
            let code = (event.data1 & 0xFFFF_0000) >> 16
            let state = (event.data1 & 0xFF00) >> 8
            guard let key = specialKeys[code], state == 0x0A || state == 0x0B else { return nil }
            return MediaKeyPress(key: key, isDown: state == 0x0A, isRepeat: event.data1 & 1 != 0,
                                 modifiers: event.modifierFlags)
        }
    }

    private func ask(_ press: MediaKeyPress) -> Bool {
        let handler = handler
        return DispatchQueue.main.sync {
            MainActor.assumeIsolated { handler(press) }
        }
    }
}
