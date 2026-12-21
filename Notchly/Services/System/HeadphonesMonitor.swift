import Foundation
import IOBluetooth
import ObjectiveC

// La idea viene de DynamicNotch (GPL-3.0), de jackson-storm: https://github.com/jackson-storm/DynamicNotch
// (BluetoothService): IOBluetooth avisa cuando se conecta un equipo de audio y se espera un poco a que
// llegue su batería. Aquí la batería, el modelo y el color se le piden directo al IOBluetoothDevice.

/// Unos audífonos (o un parlante) Bluetooth que se acaban de conectar.
struct HeadphonesActivity: Equatable {
    var name: String
    /// El Product ID de Bluetooth (0x2014 = AirPods Pro 2…); `nil` si no es de Apple ni de Beats.
    var productID: UInt16?
    var colorID: UInt8?
    /// 0–100. Con AirPods, el auricular con menos batería.
    var battery: Int?
    var kind: HeadphonesKind = .headphones

    /// El SF Symbol por si macOS no tiene la foto.
    var symbol: String { kind.symbol }
}

/// Qué tipo de equipo es, para el SF Symbol de respaldo (el de DynamicNotch).
enum HeadphonesKind: Equatable {
    case airpods, airpodsGen3, airpodsGen4, airpodsPro, airpodsMax, beats, headphones, speaker

    var symbol: String {
        switch self {
        case .airpods: "airpods"
        case .airpodsGen3: "airpods.gen3"
        case .airpodsGen4: "airpods.gen4"
        case .airpodsPro: "airpods.pro"
        case .airpodsMax: "airpodsmax"
        case .beats: "beats.headphones"
        case .headphones: "headphones"
        case .speaker: "hifispeaker.fill"
        }
    }

    /// Los Product ID de DynamicNotch (`devicePIDMap`).
    static func from(productID: UInt16?, name: String) -> HeadphonesKind {
        switch productID {
        case 0x2002, 0x200F: return .airpods
        case 0x2013: return .airpodsGen3
        case 0x2019, 0x201B: return .airpodsGen4
        case 0x200E, 0x2014, 0x2024, 0x2027: return .airpodsPro
        case 0x200A, 0x201F: return .airpodsMax
        case 0x2017, 0x2009, 0x2006, 0x200C: return .beats
        default:
            let lower = name.lowercased()
            if lower.contains("airpods max") { return .airpodsMax }
            if lower.contains("airpods pro") { return .airpodsPro }
            if lower.contains("airpods") { return .airpods }
            if lower.contains("beats") { return .beats }
            if lower.contains("speaker") || lower.contains("soundbar") { return .speaker }
            return .headphones
        }
    }
}

/// Avisa cuando se conectan unos audífonos Bluetooth. La primera vez, macOS pide permiso de Bluetooth.
@MainActor
final class HeadphonesMonitor: NSObject {
    var onConnect: ((HeadphonesActivity) -> Void)?

    private var connectNotification: IOBluetoothUserNotification?
    private var disconnectNotifications: [String: IOBluetoothUserNotification] = [:]
    /// Los que ya estaban conectados: IOBluetooth avisa de ellos al registrarse, y eso no es una conexión.
    private var connected: Set<String> = []
    private var batteryTasks: [String: Task<Void, Never>] = [:]

    /// Cuánto se espera a que macOS sepa la batería (DynamicNotch: hasta 1,8 s, mirando cada 0,3 s).
    private static let batteryWait: Duration = .seconds(1.8)
    private static let batteryStep: Duration = .milliseconds(300)

    func start() {
        guard connectNotification == nil else { return }
        for device in IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? [] where device.isConnected() {
            guard let address = device.addressString else { continue }
            connected.insert(address)
            watchDisconnect(device)
        }
        connectNotification = IOBluetoothDevice.register(forConnectNotifications: self,
                                                         selector: #selector(deviceConnected(_:device:)))
    }

    func stop() {
        connectNotification?.unregister()
        connectNotification = nil
        disconnectNotifications.values.forEach { $0.unregister() }
        disconnectNotifications = [:]
        batteryTasks.values.forEach { $0.cancel() }
        batteryTasks = [:]
        connected = []
    }

    // IOBluetooth puede avisar desde un hilo de CoreBluetooth, no siempre desde el principal: los dos
    // avisos son `nonisolated` y pasan al hilo principal. Si exigieran el principal, Swift cerraría la app.
    @objc private nonisolated func deviceConnected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        nonisolated(unsafe) let device = device
        DispatchQueue.main.async {
            MainActor.assumeIsolated { self.handleConnect(device) }
        }
    }

    @objc private nonisolated func deviceDisconnected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        nonisolated(unsafe) let device = device
        DispatchQueue.main.async {
            MainActor.assumeIsolated { self.handleDisconnect(device) }
        }
    }

    private func handleConnect(_ device: IOBluetoothDevice) {
        // Sin `connectNotification`, se detuvo mientras el aviso venía en camino.
        guard connectNotification != nil,
              let address = device.addressString, !connected.contains(address) else { return }
        connected.insert(address)
        watchDisconnect(device)
        guard Self.isAudio(device) else { return }
        // La batería llega un momento después de conectarse: se espera un poco antes de mostrarlo.
        batteryTasks[address]?.cancel()
        batteryTasks[address] = Task { [weak self] in
            let clock = ContinuousClock()
            let deadline = clock.now + Self.batteryWait
            var activity = Self.activity(for: device)
            while activity.battery == nil, clock.now < deadline, !Task.isCancelled {
                try? await Task.sleep(for: Self.batteryStep)
                activity = Self.activity(for: device)
            }
            guard let self, !Task.isCancelled, self.connected.contains(address) else { return }
            self.batteryTasks[address] = nil
            self.onConnect?(activity)
        }
    }

    private func handleDisconnect(_ device: IOBluetoothDevice) {
        guard let address = device.addressString else { return }
        connected.remove(address)
        batteryTasks.removeValue(forKey: address)?.cancel()
        disconnectNotifications.removeValue(forKey: address)?.unregister()
    }

    private func watchDisconnect(_ device: IOBluetoothDevice) {
        guard let address = device.addressString, disconnectNotifications[address] == nil else { return }
        disconnectNotifications[address] = device.register(forDisconnectNotification: self,
                                                           selector: #selector(deviceDisconnected(_:device:)))
    }

    // MARK: - El equipo

    /// Audífonos, auriculares o parlantes: la clase «audio/video» de Bluetooth, o un modelo de Apple
    /// o Beats que macOS conoce.
    private static func isAudio(_ device: IOBluetoothDevice) -> Bool {
        let majorClass = (device.classOfDevice >> 8) & 0x1F
        if majorClass == 0x04 { return true }
        return productID(device).flatMap { HeadphoneArtwork.modelName(productID: $0) } != nil
    }

    private static func activity(for device: IOBluetoothDevice) -> HeadphonesActivity {
        let name = device.name ?? "Headphones"
        let product = productID(device)
        return HeadphonesActivity(name: name, productID: product, colorID: byte(device, "colorID"),
                                  battery: battery(device), kind: .from(productID: product, name: name))
    }

    /// Lo mismo que muestra el menú de Bluetooth. Con AirPods, el auricular con menos batería (el
    /// estuche no cuenta); con unos de diadema, su batería sola.
    private static func battery(_ device: IOBluetoothDevice) -> Int? {
        let buds = ["batteryPercentLeft", "batteryPercentRight"].compactMap { percent(device, $0) }
        if let lowest = buds.min() { return lowest }
        return percent(device, "batteryPercentSingle") ?? percent(device, "batteryPercentCombined")
    }

    private static func percent(_ device: IOBluetoothDevice, _ selector: String) -> Int? {
        guard let value = byte(device, selector), value > 0, value <= 100 else { return nil }
        return Int(value)
    }

    /// `productID` es privado en IOBluetoothDevice; solo sirve con Apple y Beats.
    private static func productID(_ device: IOBluetoothDevice) -> UInt16? {
        let selector = Selector(("productID"))
        guard let method = class_getInstanceMethod(type(of: device), selector) else { return nil }
        typealias Getter = @convention(c) (AnyObject, Selector) -> UInt16
        let value = unsafeBitCast(method_getImplementation(method), to: Getter.self)(device, selector)
        return value == 0 ? nil : value
    }

    /// Los métodos privados de IOBluetoothDevice que devuelven un byte (`batteryPercentLeft`, `colorID`…).
    private static func byte(_ device: IOBluetoothDevice, _ name: String) -> UInt8? {
        let selector = Selector((name))
        guard let method = class_getInstanceMethod(type(of: device), selector) else { return nil }
        typealias Getter = @convention(c) (AnyObject, Selector) -> UInt8
        return unsafeBitCast(method_getImplementation(method), to: Getter.self)(device, selector)
    }
}
