@preconcurrency import CoreGraphics
import Foundation

/// Escucha todas las teclas del sistema (también en otras apps) con un `CGEventTap` de solo
/// escucha: ve las teclas pero no puede cambiarlas ni bloquearlas. Necesita el permiso de
/// Monitorización de entrada; sin él, `start()` devuelve `false`.
///
/// Corre en un hilo propio, no en el principal: así el sonido no espera a las animaciones del notch.
final class KeyEventTap: @unchecked Sendable {
    /// `keyCode` es el código de macOS; `down`, si la tecla bajó o subió.
    typealias Handler = @Sendable (_ keyCode: UInt16, _ down: Bool) -> Void

    private let handler: Handler
    private let lock = NSLock()
    private var tap: CFMachPort?
    private var runLoop: CFRunLoop?

    init(handler: @escaping Handler) {
        self.handler = handler
    }

    deinit { stop() }

    var isRunning: Bool {
        lock.lock()
        defer { lock.unlock() }
        return tap != nil
    }

    /// `false` si macOS no dejó crear la escucha (falta el permiso).
    func start() -> Bool {
        // El candado se suelta antes de esperar al hilo: ese hilo también lo necesita para avisar, y si
        // aquí siguiera tomado, los dos se esperarían para siempre (el notch ni llegaba a abrirse).
        let created: (port: CFMachPort, source: CFRunLoopSource)?
        lock.lock()
        if tap != nil {
            lock.unlock()
            return true
        }
        created = makeTap()
        if let created { tap = created.port }
        lock.unlock()
        guard let (port, source) = created else { return false }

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
        thread.name = "com.notchly.keytap"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
        return true
    }

    /// La escucha y su fuente para el run loop; `nil` si macOS no dejó crearla (falta el permiso).
    private func makeTap() -> (port: CFMachPort, source: CFRunLoopSource)? {
        let events: [CGEventType] = [.keyDown, .keyUp, .flagsChanged]
        let mask = events.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            if let userInfo {
                Unmanaged<KeyEventTap>.fromOpaque(userInfo).takeUnretainedValue().receive(type, event)
            }
            return Unmanaged.passUnretained(event)
        }
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
            eventsOfInterest: mask, callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ), let source = CFMachPortCreateRunLoopSource(nil, port, 0) else { return nil }
        return (port, source)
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

    fileprivate func receive(_ type: CGEventType, _ event: CGEvent) {
        // Lo que escribe el dictado no es una tecla tuya.
        if event.getIntegerValueField(.eventSourceUserData) == TextTyper.eventMark { return }
        let keyCode = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
        switch type {
        case .keyDown:
            // Mantener la tecla apretada repite el evento: el sonido es uno por pulsación.
            guard event.getIntegerValueField(.keyboardEventAutorepeat) == 0 else { return }
            handler(keyCode, true)
        case .keyUp:
            handler(keyCode, false)
        case .flagsChanged:
            if let mask = KeyCodeMap.deviceMask(for: keyCode) {
                handler(keyCode, event.flags.rawValue & mask != 0)
            } else {
                // Bloq Mayús: solo avisa al cambiar de estado, sin «soltar».
                handler(keyCode, true)
                handler(keyCode, false)
            }
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            // macOS apaga la escucha si tarda demasiado; se vuelve a prender.
            lock.lock()
            let port = tap
            lock.unlock()
            if let port { CGEvent.tapEnable(tap: port, enable: true) }
        default:
            break
        }
    }
}
