import CoreGraphics
import Foundation

/// Avisa cuando se activa o se desactiva el Caps Lock.
///
/// Mira el estado del teclado 10 veces por segundo con `CGEventSource.flagsState`, que no pide ningún
/// permiso. Un monitor global de teclas (`NSEvent.addGlobalMonitorForEvents`) sí pediría Monitorización
/// de entrada o Accesibilidad. Leer un estado cuesta casi nada.
@MainActor
final class CapsLockMonitor {
    /// `true` si se acaba de activar, `false` si se acaba de desactivar. No se llama al arrancar.
    var onChange: ((Bool) -> Void)?

    private var timer: Timer?
    private var isOn = false

    private static var isCapsLockOn: Bool {
        CGEventSource.flagsState(.combinedSessionState).contains(.maskAlphaShift)
    }

    func start() {
        guard timer == nil else { return }
        // El estado de antes no es un cambio.
        isOn = Self.isCapsLockOn
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func check() {
        let now = Self.isCapsLockOn
        guard now != isOn else { return }
        isOn = now
        onChange?(now)
    }
}
