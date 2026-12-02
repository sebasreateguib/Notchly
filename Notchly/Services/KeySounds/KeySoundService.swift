import CoreGraphics
import Foundation

/// Sonidos de teclado mecánico al teclear, en cualquier app (como Mechvibes).
///
/// Junta las tres piezas: `KeyEventTap` (captura las teclas), `KeySoundPack` (los sonidos) y
/// `KeySoundEngine` (los reproduce). Sigue los ajustes: al prender, apagar, cambiar de pack o de
/// volumen, se acomoda solo.
///
/// Ver las teclas de todo el sistema pide el permiso de Monitorización de entrada. Sin él, la
/// escucha no se puede crear y se vuelve a intentar cada par de segundos: cuando lo das en
/// Ajustes del Sistema, empieza a sonar sin reiniciar la app.
@MainActor
final class KeySoundService {
    private let engine = KeySoundEngine()
    private var tap: KeyEventTap?
    private var retryTimer: Timer?
    private var defaultsObserver: NSObjectProtocol?
    /// El pack que está cargado o cargándose, para no recargarlo por cada cambio de ajustes.
    private var loadedPackID: String?
    private var loadTask: Task<Void, Never>?
    private var hasAskedForAccess = false

    func start() {
        guard defaultsObserver == nil else { return }
        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.apply() }
        }
        apply()
    }

    func stop() {
        if let defaultsObserver { NotificationCenter.default.removeObserver(defaultsObserver) }
        defaultsObserver = nil
        deactivate()
    }

    /// Si macOS ya dejó a Notchly ver las teclas.
    static var hasAccess: Bool { CGPreflightListenEventAccess() }

    // MARK: - Ajustes

    private func apply() {
        guard NotchSettings.keySoundsEnabled else {
            deactivate()
            return
        }
        engine.setVolume(Float(NotchSettings.keySoundsVolume))
        loadPackIfNeeded()
        startTapIfNeeded()
    }

    private func deactivate() {
        loadTask?.cancel()
        loadTask = nil
        loadedPackID = nil
        hasAskedForAccess = false
        retryTimer?.invalidate()
        retryTimer = nil
        tap?.stop()
        tap = nil
        engine.stop()
    }

    private func loadPackIfNeeded() {
        let id = NotchSettings.keySoundsPack
        guard id != loadedPackID else { return }
        let packs = KeySoundPack.available()
        guard let info = packs.first(where: { $0.id == id }) ?? packs.first else { return }
        loadedPackID = id

        let volume = Float(NotchSettings.keySoundsVolume)
        loadTask?.cancel()
        loadTask = Task { [engine] in
            // Decodificar el audio tarda un rato: fuera del hilo principal.
            let pack = await Task.detached(priority: .userInitiated) { try? KeySoundPack.load(info) }.value
            guard !Task.isCancelled, let pack else { return }
            engine.start(pack: pack, volume: volume)
        }
    }

    // MARK: - Captura de teclas

    private func startTapIfNeeded() {
        guard tap == nil else { return }
        if !Self.hasAccess, !hasAskedForAccess {
            // Una sola vez por vez que se prende: macOS muestra su aviso y agrega la app a la lista.
            hasAskedForAccess = true
            CGRequestListenEventAccess()
        }
        let engine = engine
        let candidate = KeyEventTap { keyCode, down in
            // Con la Mac bloqueada (escribiendo la contraseña) o la pantalla dormida, no suena nada.
            guard !SoundSilence.isSilenced, let name = KeyCodeMap.name(for: keyCode) else { return }
            engine.key(name, down: down)
        }
        if candidate.start() {
            tap = candidate
            retryTimer?.invalidate()
            retryTimer = nil
        } else if retryTimer == nil {
            retryTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.startTapIfNeeded() }
            }
        }
    }
}
