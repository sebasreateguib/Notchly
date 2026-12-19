import AppKit
import os

/// Observa si la Mac está bloqueada y si la pantalla está dormida.
@MainActor
@Observable
final class ScreenLockMonitor {
    private(set) var isLocked = false
    private(set) var isScreenAsleep = false

    private var distributedObservers: [NSObjectProtocol] = []
    private var workspaceObservers: [NSObjectProtocol] = []

    func start() {
        guard distributedObservers.isEmpty else { return }

        let distributed = DistributedNotificationCenter.default()
        distributedObservers = [
            distributed.addObserver(
                forName: Notification.Name("com.apple.screenIsLocked"),
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.isLocked = true; SoundSilence.update(locked: true) }
            },
            distributed.addObserver(
                forName: Notification.Name("com.apple.screenIsUnlocked"),
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.isLocked = false
                    SoundSilence.update(locked: false)
                    // Por si se perdió el aviso de que la pantalla encendió: nada se queda congelado.
                    ScreenSleep.shared.update(false)
                }
            },
        ]

        let workspace = NSWorkspace.shared.notificationCenter
        workspaceObservers = [
            workspace.addObserver(
                forName: NSWorkspace.screensDidSleepNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.isScreenAsleep = true
                    SoundSilence.update(asleep: true)
                    ScreenSleep.shared.update(true)
                }
            },
            workspace.addObserver(
                forName: NSWorkspace.screensDidWakeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.isScreenAsleep = false
                    SoundSilence.update(asleep: false, woke: Date())
                    ScreenSleep.shared.update(false)
                }
            },
        ]
    }

    func stop() {
        let distributed = DistributedNotificationCenter.default()
        for observer in distributedObservers { distributed.removeObserver(observer) }
        distributedObservers.removeAll()

        let workspace = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers { workspace.removeObserver(observer) }
        workspaceObservers.removeAll()
    }
}

/// ¿Tiene que callar Notchly? Con la Mac bloqueada o la pantalla dormida no suena nada: ni el clic de
/// volumen y brillo, ni el «pop» del volumen, ni el teclado mecánico. Se puede leer desde cualquier hilo
/// (la escucha de teclas corre fuera del principal); la actualiza `ScreenLockMonitor`.
enum SoundSilence {
    private struct State {
        var locked = false
        var asleep = false
        var woke = Date.distantPast
    }

    private static let state = OSAllocatedUnfairLock(initialState: State())
    /// Al abrir la tapa, macOS sube el brillo solo: ese cambio tampoco suena.
    private static let wakeQuietPeriod: TimeInterval = 5

    static func update(locked: Bool? = nil, asleep: Bool? = nil, woke: Date? = nil) {
        state.withLock {
            if let locked { $0.locked = locked }
            if let asleep { $0.asleep = asleep }
            if let woke { $0.woke = woke }
        }
    }

    /// Bloqueada o con la pantalla dormida.
    static var isSilenced: Bool {
        state.withLock { $0.locked || $0.asleep }
    }

    /// Acaba de despertar: el brillo que cambia es el automático, no uno que moviste tú.
    static var isJustWoken: Bool {
        state.withLock { Date().timeIntervalSince($0.woke) < wakeQuietPeriod }
    }

    /// El clic de la línea de volumen o de brillo.
    static func allowsLevelClick(brightness: Bool) -> Bool {
        !isSilenced && !(brightness && isJustWoken)
    }
}
