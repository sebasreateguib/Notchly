import AudioToolbox
import CoreAudio
import Foundation

/// Lee y cambia el volumen del dispositivo de salida activo usando CoreAudio.
/// Escucha cambios del sistema para mantenerse sincronizado con las teclas de volumen.
@MainActor
@Observable
final class SystemVolumeService {
    private(set) var volume: Float = 0.5
    private(set) var isMuted = false
    /// `false` en salidas sin control de volumen (p. ej. algunos monitores HDMI/DisplayPort).
    private(set) var isAvailable = false

    /// Cambiaste el volumen o el silencio (con las teclas, el Centro de control o una app). No se
    /// llama al arrancar ni al cambiar de salida (por ejemplo, al conectar audífonos).
    var onChange: ((Float, Bool) -> Void)?
    /// La próxima lectura es de un dispositivo nuevo: no cuenta como un cambio.
    private var isFirstReading = true

    private var currentDevice: AudioDeviceID = kAudioObjectUnknown
    private var defaultDeviceListener: AudioObjectPropertyListenerBlock?
    private var devicePropertyListener: AudioObjectPropertyListenerBlock?

    private static var defaultOutputAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )

    private static var volumeAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain
    )

    private static var muteAddress = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyMute,
        mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain
    )

    func start() {
        guard defaultDeviceListener == nil else { return }

        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in self?.attachToDefaultOutputDevice() }
        }
        defaultDeviceListener = listener

        var address = Self.defaultOutputAddress
        AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            DispatchQueue.main,
            listener
        )

        attachToDefaultOutputDevice()
    }

    func stop() {
        detachFromCurrentDevice()

        if let listener = defaultDeviceListener {
            var address = Self.defaultOutputAddress
            AudioObjectRemovePropertyListenerBlock(
                AudioObjectID(kAudioObjectSystemObject),
                &address,
                DispatchQueue.main,
                listener
            )
            defaultDeviceListener = nil
        }
    }

    /// La salida deja cambiar el volumen (algunas lo muestran pero no lo dejan tocar).
    var canSetVolume: Bool { isAvailable && isSettable(Self.volumeAddress) }
    var canMute: Bool { isSettable(Self.muteAddress) }

    private func isSettable(_ address: AudioObjectPropertyAddress) -> Bool {
        guard currentDevice != kAudioObjectUnknown else { return false }
        var address = address
        var settable: DarwinBoolean = false
        return AudioObjectHasProperty(currentDevice, &address)
            && AudioObjectIsPropertySettable(currentDevice, &address, &settable) == noErr
            && settable.boolValue
    }

    func setVolume(_ newVolume: Float) {
        guard currentDevice != kAudioObjectUnknown, isAvailable else { return }
        let clamped = min(1, max(0, newVolume))
        volume = clamped

        var value = clamped
        var address = Self.volumeAddress
        AudioObjectSetPropertyData(
            currentDevice,
            &address,
            0,
            nil,
            UInt32(MemoryLayout<Float32>.size),
            &value
        )

        // Si el usuario sube el volumen estando en silencio, desactiva mute automáticamente.
        if clamped > 0, isMuted {
            setMuted(false)
        }
    }

    func setMuted(_ muted: Bool) {
        guard currentDevice != kAudioObjectUnknown else { return }
        var address = Self.muteAddress
        guard AudioObjectHasProperty(currentDevice, &address) else { return }

        var value: UInt32 = muted ? 1 : 0
        AudioObjectSetPropertyData(
            currentDevice,
            &address,
            0,
            nil,
            UInt32(MemoryLayout<UInt32>.size),
            &value
        )
        isMuted = muted
    }

    // MARK: - Privado

    private func attachToDefaultOutputDevice() {
        detachFromCurrentDevice()

        var deviceID = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = Self.defaultOutputAddress
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &deviceID
        )
        guard status == noErr, deviceID != kAudioObjectUnknown else {
            isAvailable = false
            return
        }

        currentDevice = deviceID
        isFirstReading = true

        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in self?.refresh() }
        }
        devicePropertyListener = listener

        var volumeAddr = Self.volumeAddress
        if AudioObjectHasProperty(deviceID, &volumeAddr) {
            AudioObjectAddPropertyListenerBlock(deviceID, &volumeAddr, DispatchQueue.main, listener)
        }

        var muteAddr = Self.muteAddress
        if AudioObjectHasProperty(deviceID, &muteAddr) {
            AudioObjectAddPropertyListenerBlock(deviceID, &muteAddr, DispatchQueue.main, listener)
        }

        refresh()
    }

    private func detachFromCurrentDevice() {
        guard currentDevice != kAudioObjectUnknown, let listener = devicePropertyListener else {
            currentDevice = kAudioObjectUnknown
            devicePropertyListener = nil
            return
        }

        var volumeAddr = Self.volumeAddress
        AudioObjectRemovePropertyListenerBlock(currentDevice, &volumeAddr, DispatchQueue.main, listener)

        var muteAddr = Self.muteAddress
        AudioObjectRemovePropertyListenerBlock(currentDevice, &muteAddr, DispatchQueue.main, listener)

        currentDevice = kAudioObjectUnknown
        devicePropertyListener = nil
    }

    private func refresh() {
        let before = (volume, isMuted)
        defer {
            if isFirstReading {
                isFirstReading = false
            } else if abs(volume - before.0) > 0.001 || isMuted != before.1 {
                onChange?(volume, isMuted)
            }
        }
        guard currentDevice != kAudioObjectUnknown else {
            isAvailable = false
            return
        }

        var volumeAddr = Self.volumeAddress
        guard AudioObjectHasProperty(currentDevice, &volumeAddr) else {
            isAvailable = false
            return
        }

        var value: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        let status = AudioObjectGetPropertyData(currentDevice, &volumeAddr, 0, nil, &size, &value)
        isAvailable = (status == noErr)
        if status == noErr {
            volume = min(1, max(0, value))
        }

        var muteAddr = Self.muteAddress
        if AudioObjectHasProperty(currentDevice, &muteAddr) {
            var muted: UInt32 = 0
            var muteSize = UInt32(MemoryLayout<UInt32>.size)
            if AudioObjectGetPropertyData(currentDevice, &muteAddr, 0, nil, &muteSize, &muted) == noErr {
                isMuted = (muted != 0)
            }
        } else {
            isMuted = false
        }
    }
}
