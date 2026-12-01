import CoreAudio
import Foundation

/// Por dónde sale el sonido: unos altavoces, audífonos o una pantalla.
struct AudioOutput: Identifiable, Equatable {
    let id: AudioDeviceID
    let name: String
    /// El icono de SF Symbols que le corresponde.
    let symbol: String
}

/// Las salidas de audio de la Mac (CoreAudio) y cuál se usa. No pide permisos.
enum AudioOutputs {
    static func all() -> [AudioOutput] {
        var address = address(kAudioHardwarePropertyDevices)
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap(output)
    }

    static func current() -> AudioOutput? {
        var address = address(kAudioHardwarePropertyDefaultOutputDevice)
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
                                         &size, &id) == noErr else { return nil }
        return output(id)
    }

    static func select(_ output: AudioOutput) {
        var address = address(kAudioHardwarePropertyDefaultOutputDevice)
        var id = output.id
        AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
                                   UInt32(MemoryLayout<AudioDeviceID>.size), &id)
    }

    /// `nil` si el dispositivo no sirve para sacar sonido (un micrófono, uno oculto o uno combinado).
    private static func output(_ id: AudioDeviceID) -> AudioOutput? {
        var streams = address(kAudioDevicePropertyStreams, scope: kAudioDevicePropertyScopeOutput)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &size) == noErr, size > 0,
              number(id, kAudioDevicePropertyIsHidden) != 1,
              // Los auxiliares de algunas apps no se pueden elegir como salida.
              number(id, kAudioDevicePropertyDeviceCanBeDefaultDevice,
                     scope: kAudioDevicePropertyScopeOutput) != 0,
              let name = name(id)
        else { return nil }
        let transport = number(id, kAudioDevicePropertyTransportType) ?? 0
        guard transport != kAudioDeviceTransportTypeAggregate else { return nil }
        return AudioOutput(id: id, name: name, symbol: symbol(name: name, transport: transport))
    }

    private static func symbol(name: String, transport: UInt32) -> String {
        if name.localizedCaseInsensitiveContains("AirPods Max") { return "airpodsmax" }
        if name.localizedCaseInsensitiveContains("AirPods Pro") { return "airpodspro" }
        if name.localizedCaseInsensitiveContains("AirPods") { return "airpods" }
        if name.localizedCaseInsensitiveContains("Beats") { return "beats.headphones" }
        if name.localizedCaseInsensitiveContains("Headphone") { return "headphones" }
        switch transport {
        case kAudioDeviceTransportTypeBuiltIn: return "laptopcomputer"
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return "headphones"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: return "display"
        case kAudioDeviceTransportTypeAirPlay: return "airplayaudio"
        default: return "hifispeaker"
        }
    }

    private static func address(_ selector: AudioObjectPropertySelector,
                                scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal)
        -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    private static func number(_ id: AudioDeviceID, _ selector: AudioObjectPropertySelector,
                               scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> UInt32? {
        var address = address(selector, scope: scope)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    private static func name(_ id: AudioDeviceID) -> String? {
        var address = address(kAudioObjectPropertyName)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }
}
