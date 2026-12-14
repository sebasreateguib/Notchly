import CoreWLAN
import Foundation
import Network

// Adaptado de DynamicNotch (GPL-3.0), de jackson-storm: https://github.com/jackson-storm/DynamicNotch
// (WifiMonitor y HotspotBatteryMonitor).

/// Avisa cuando la Mac se conecta al hotspot de tu iPhone (o de otro equipo) y, si macOS lo sabe,
/// cuánta batería le queda a ese equipo.
///
/// - Hotspot: macOS marca como «caro» (`isExpensive`) el Wi-Fi de un hotspot personal, y CoreWLAN
///   recuerda el último equipo de Apple al que te uniste (`lastTetherDeviceJoined`, privado).
/// - Batería: el framework privado Sharing (`SFRemoteHotspotSession`) busca los hotspots cercanos de
///   tu cuenta y dice la batería de cada uno, la misma que muestra el menú de Wi-Fi.
@MainActor
final class HotspotMonitor: NSObject {
    /// Te conectaste (`true`) o te desconectaste (`false`) de un hotspot.
    var onChange: ((Bool) -> Void)?
    /// La batería del equipo que comparte la conexión, de 0 a 100.
    var onBattery: ((Int) -> Void)?

    private(set) var isActive = false
    private(set) var battery: Int?

    private var pathMonitor: NWPathMonitor?
    private var session: NSObject?
    private var isBrowsing = false

    func start() {
        guard pathMonitor == nil else { return }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let wifi = path.status == .satisfied && path.usesInterfaceType(.wifi)
            let expensive = path.isExpensive
            Task { @MainActor [weak self] in
                self?.update(isHotspot: wifi && (expensive || Self.isJoinedToTether()))
            }
        }
        monitor.start(queue: DispatchQueue(label: "com.notchly.hotspot"))
        pathMonitor = monitor
    }

    func stop() {
        pathMonitor?.cancel()
        pathMonitor = nil
        stopBrowsing()
        if isActive {
            isActive = false
            onChange?(false)
        }
    }

    private func update(isHotspot: Bool) {
        guard isHotspot != isActive else { return }
        isActive = isHotspot
        battery = nil
        if isHotspot { startBrowsing() } else { stopBrowsing() }
        onChange?(isHotspot)
    }

    /// El Wi-Fi de ahora es el del último equipo de Apple al que te uniste como hotspot. Sin permiso de
    /// ubicación, macOS no dice el nombre de la red: entonces basta con que haya uno.
    private nonisolated static func isJoinedToTether() -> Bool {
        guard let interface = CWWiFiClient.shared().interface() else { return false }
        let selector = Selector(("lastTetherDeviceJoined"))
        guard interface.responds(to: selector),
              let device = interface.perform(selector)?.takeUnretainedValue() as? NSObject else { return false }
        if let name = device.value(forKey: "deviceName") as? String, let ssid = interface.ssid() {
            return name == ssid
        }
        return false
    }

    // MARK: - Batería del hotspot

    private func startBrowsing() {
        if session == nil {
            guard let bundle = Bundle(path: "/System/Library/PrivateFrameworks/Sharing.framework"), bundle.load(),
                  let type = NSClassFromString("SFRemoteHotspotSession") as? NSObject.Type else { return }
            let session = type.init()
            session.setValue(self, forKey: "delegate")
            self.session = session
        }
        guard let session, !isBrowsing else { return }
        isBrowsing = true
        session.perform(Selector(("startBrowsing")))
    }

    private func stopBrowsing() {
        guard let session, isBrowsing else { return }
        isBrowsing = false
        session.perform(Selector(("stopBrowsing")))
    }

    /// Lo llama Sharing con los hotspots que encuentra.
    @objc nonisolated func session(_ session: AnyObject, updatedFoundDevices devices: [NSObject]) {
        let level = devices.lazy
            .compactMap { ($0.value(forKey: "batteryLife") as? NSNumber)?.intValue }
            .first { $0 > 0 }
        guard let level else { return }
        Task { @MainActor [weak self] in
            guard let self, self.isActive, self.battery != level else { return }
            self.battery = min(100, level)
            self.onBattery?(min(100, level))
        }
    }
}
