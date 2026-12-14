import AppKit

// La técnica (las notificaciones 1502 y 1503 del servidor de ventanas y `CGSIsScreenWatcherPresent`)
// viene de DynamicNotch (GPL-3.0), de jackson-storm: https://github.com/jackson-storm/DynamicNotch

/// Avisa cuando algo empieza o deja de grabar (o compartir) la pantalla: la grabación de macOS
/// (⇧⌘5), QuickTime, OBS, una llamada que comparte pantalla…
///
/// macOS no tiene una API pública para esto. El servidor de ventanas sí sabe si hay alguien mirando
/// la pantalla (`CGSIsScreenWatcherPresent`) y avisa cuando eso cambia (eventos 1502 y 1503). Por si
/// algún aviso se pierde, también se pregunta cada 2 segundos.
///
/// Una captura de pantalla también «mira» la pantalla, pero solo un instante (o mientras eliges la
/// zona): por eso una grabación solo cuenta si dura más de `settleDelay`.
@MainActor
final class ScreenRecordingMonitor {
    /// Empezó (con la hora en que empezó) o terminó (`nil`) una grabación.
    var onChange: ((Date?) -> Void)?

    private(set) var startedAt: Date?
    private var timer: Timer?
    private var settleTask: Task<Void, Never>?
    private var isWatched = false
    private static var registered = false

    /// Lo que tiene que durar para contar como grabación.
    private static let settleDelay: Duration = .seconds(1.5)

    func start() {
        guard timer == nil else { return }
        Self.monitor = self
        if !Self.registered {
            // Sin contexto: el callback busca el monitor en `Self.monitor`.
            let connected = CGSRegisterNotifyProc(screenWatcherChanged, 1502, nil)
            let disconnected = CGSRegisterNotifyProc(screenWatcherChanged, 1503, nil)
            Self.registered = connected || disconnected
        }
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        check()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        settleTask?.cancel()
        settleTask = nil
        isWatched = false
        if Self.monitor === self { Self.monitor = nil }
        if startedAt != nil {
            startedAt = nil
            onChange?(nil)
        }
    }

    /// El que recibe los avisos del servidor de ventanas (hay uno solo).
    fileprivate static weak var monitor: ScreenRecordingMonitor?

    fileprivate func check() {
        guard timer != nil else { return }
        let watched = CGSIsScreenWatcherPresent()
        guard watched != isWatched else { return }
        isWatched = watched
        settleTask?.cancel()
        if watched {
            let since = Date()
            settleTask = Task { [weak self] in
                try? await Task.sleep(for: Self.settleDelay)
                guard let self, !Task.isCancelled, self.isWatched, self.startedAt == nil else { return }
                self.startedAt = since
                self.onChange?(since)
            }
        } else if startedAt != nil {
            startedAt = nil
            onChange?(nil)
        }
    }
}

/// El servidor de ventanas avisa en el run loop principal.
private func screenWatcherChanged(_ event: Int32, _ data: UnsafeMutableRawPointer?, _ length: UInt32,
                                  _ context: UnsafeMutableRawPointer?) {
    DispatchQueue.main.async {
        MainActor.assumeIsolated { ScreenRecordingMonitor.monitor?.check() }
    }
}

// MARK: - API privada de CGS

@_silgen_name("CGSIsScreenWatcherPresent")
private func CGSIsScreenWatcherPresent() -> Bool

@_silgen_name("CGSRegisterNotifyProc")
private func CGSRegisterNotifyProc(
    _ callback: @convention(c) (Int32, UnsafeMutableRawPointer?, UInt32, UnsafeMutableRawPointer?) -> Void,
    _ event: Int32,
    _ context: UnsafeMutableRawPointer?
) -> Bool
