import Foundation
import IOKit.ps

/// Avisa cuando conectas el cargador, cuando la carga baja del umbral (Ajustes, 20 % de fábrica),
/// cuando termina de cargar y cuando se activa el modo de bajo consumo.
///
/// macOS avisa con `IOPSNotificationCreateRunLoopSource` cada vez que cambia la batería, también el
/// porcentaje mientras carga. Solo cuenta el paso de batería a corriente: al arrancar, aunque ya
/// estés conectado, no se dispara. En una Mac de escritorio, sin batería interna, no hay avisos.
@MainActor
final class BatteryService {
    /// Conectaste el cargador. La carga va de 0 a 1.
    var onPluggedIn: ((Float) -> Void)?
    /// La carga bajó al umbral (`lowThreshold`) sin cargador. Una vez por bajada: no vuelve a avisar
    /// hasta que la carga suba por encima del umbral. La carga va de 0 a 1.
    var onLowBattery: ((Float) -> Void)?
    /// Se activó el modo de bajo consumo. Recibe la carga actual.
    var onLowPowerEnabled: ((Float) -> Void)?
    /// Terminó de cargar con el cargador puesto. Una vez por carga: vuelve a avisar después de
    /// desconectarlo o de que la carga baje del 95 %.
    var onFull: ((Float) -> Void)?

    /// El umbral de la batería baja, de 0 a 1 (Ajustes → General → Low battery threshold).
    static var lowThreshold: Float { Float(NotchSettings.lowBatteryThreshold) / 100 }

    private var source: CFRunLoopSource?
    /// `nil` hasta la primera lectura: esa no cuenta como un cambio.
    private var wasOnAC: Bool?
    /// Ya se avisó (o ya estaba baja al arrancar) en esta bajada. `nil` hasta la primera lectura.
    private var lowAlerted: Bool?
    /// Ya se avisó (o ya estaba llena al arrancar) en esta carga. `nil` hasta la primera lectura.
    private var fullAlerted: Bool?
    private var lowPowerObserver: NSObjectProtocol?
    private var wasLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    func start() {
        guard source == nil else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let created = IOPSNotificationCreateRunLoopSource(batteryPowerChanged, context) else { return }
        let source = created.takeRetainedValue()
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        self.source = source
        wasLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        lowPowerObserver = NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.lowPowerChanged() }
        }
        poll()
    }

    func stop() {
        if let source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        source = nil
        wasOnAC = nil
        lowAlerted = nil
        fullAlerted = nil
        if let lowPowerObserver { NotificationCenter.default.removeObserver(lowPowerObserver) }
        lowPowerObserver = nil
    }

    fileprivate func poll() {
        guard let reading = Self.read() else { return }
        let was = wasOnAC
        wasOnAC = reading.onAC

        // Carga baja: se arma al subir del umbral, se dispara al bajar de él sin cargador.
        let isLow = reading.fraction <= Self.lowThreshold
        if lowAlerted == nil {
            lowAlerted = isLow  // al arrancar, aunque ya esté baja, no cuenta
        } else if !isLow {
            lowAlerted = false
        } else if !reading.onAC, lowAlerted == false {
            lowAlerted = true
            onLowBattery?(reading.fraction)
        }

        // Carga completa: se arma al desconectar o al bajar del 95 %, se dispara al llegar al 100 %
        // con el cargador puesto.
        if fullAlerted == nil {
            fullAlerted = reading.isFull
        } else if !reading.onAC || reading.fraction < 0.95 {
            fullAlerted = false
        } else if reading.isFull, fullAlerted == false {
            fullAlerted = true
            onFull?(reading.fraction)
        }

        guard was == false, reading.onAC else { return }
        onPluggedIn?(reading.fraction)
    }

    private func lowPowerChanged() {
        let enabled = ProcessInfo.processInfo.isLowPowerModeEnabled
        defer { wasLowPower = enabled }
        // Solo con batería interna, y solo al activarse (apagarlo no avisa).
        guard enabled, !wasLowPower, let reading = Self.read() else { return }
        onLowPowerEnabled?(reading.fraction)
    }

    private struct Reading {
        var onAC: Bool
        var fraction: Float

        /// Al 100 % con el cargador puesto. No basta con que macOS la dé por cargada: con la carga
        /// optimizada lo hace al 80 %.
        var isFull: Bool { onAC && fraction >= 0.995 }
    }

    /// La batería interna, si hay una, y si la Mac está tomando corriente de afuera.
    private static func read() -> Reading? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() else { return nil }

        let providing = IOPSGetProvidingPowerSourceType(blob)?.takeUnretainedValue() as String?
        let onAC = providing == kIOPMACPowerKey || providing == kIOPMUPSPowerKey

        for case let source as CFTypeRef in list as NSArray {
            guard let description = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() else { continue }
            let info = description as NSDictionary
            guard info[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }
            if (info[kIOPSIsPresentKey] as? NSNumber)?.boolValue == false { continue }
            let current = (info[kIOPSCurrentCapacityKey] as? NSNumber)?.doubleValue ?? 0
            let maxCapacity = (info[kIOPSMaxCapacityKey] as? NSNumber)?.doubleValue ?? 0
            guard maxCapacity > 0 else { continue }
            return Reading(onAC: onAC, fraction: Float(min(1, max(0, current / maxCapacity))))
        }
        return nil
    }
}

/// El aviso de IOKit llega en el run loop principal, el mismo donde se agregó la fuente.
private func batteryPowerChanged(_ context: UnsafeMutableRawPointer?) {
    guard let context else { return }
    // El puntero no cruza de hilo: el callback ya está en el run loop principal.
    nonisolated(unsafe) let raw = context
    MainActor.assumeIsolated {
        Unmanaged<BatteryService>.fromOpaque(raw).takeUnretainedValue().poll()
    }
}
