import AppKit
import os

/// Avisa cuando arrastras un archivo (o un link o texto) hasta el notch, para abrirlo en el shelf.
///
/// No usa una zona invisible encima de la pantalla: esa zona atraparía también los clics normales
/// en la barra de menú. En cambio:
/// 1. Al apretar el botón del mouse (`leftMouseDown`, observable sin permisos) anota el contador del
///    portapapeles de arrastre de macOS.
/// 2. Mientras el botón siga apretado, revisa 30 veces por segundo: si el contador cambió, empezó
///    un arrastre de verdad (y no, por ejemplo, una selección de texto); si el cursor llega a la
///    zona del notch, avisa.
/// 3. Se da cuenta de que soltaste mirando el estado del botón (`pressedMouseButtons`), no esperando
///    el evento de soltar: durante un arrastre desde el Finder, macOS no siempre se lo pasa a otras
///    apps, y entonces el detector quedaba trabado.
@MainActor
final class FileDragDetector {
    /// Zona que abre el notch, en coordenadas de pantalla (AppKit).
    var zone: () -> CGRect = { .null }
    var onEnterZone: () -> Void = {}
    var onDragEnded: () -> Void = {}
    /// Cualquier clic que se suelta (termina también los arrastres que salen del shelf).
    var onMouseUp: () -> Void = {}
    /// Para ignorar los arrastres que empiezan en el mismo shelf.
    var isDraggingFromShelf: () -> Bool = { false }

    private var monitors: [Any] = []
    private var timer: Timer?
    private var changeCountAtMouseDown = 0
    private var isDragActive = false
    private var isInside = false
    private let log = Logger(subsystem: "com.notchly.Notchly", category: "FileDrag")

    func start() {
        guard monitors.isEmpty else { return }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.mouseDown() }
        }) {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.mouseDown() }
            return event
        }) {
            monitors.append(local)
        }
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        timer?.invalidate()
        timer = nil
    }

    private func mouseDown() {
        changeCountAtMouseDown = NSPasteboard(name: .drag).changeCount
        isDragActive = false
        isInside = false
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func poll() {
        // Soltaste el botón: terminó el clic o el arrastre.
        guard NSEvent.pressedMouseButtons & 1 != 0 else {
            timer?.invalidate()
            timer = nil
            if isDragActive {
                log.debug("arrastre terminado")
                onDragEnded()
            }
            isDragActive = false
            isInside = false
            onMouseUp()
            return
        }

        let pasteboard = NSPasteboard(name: .drag)
        if !isDragActive, pasteboard.changeCount != changeCountAtMouseDown {
            changeCountAtMouseDown = pasteboard.changeCount
            let types = pasteboard.types ?? []
            isDragActive = !isDraggingFromShelf()
                && (types.contains(.fileURL) || types.contains(.URL) || types.contains(.string))
            log.debug("arrastre empezado (válido: \(self.isDragActive), tipos: \(types.map(\.rawValue), privacy: .public))")
        }
        guard isDragActive else { return }

        let inside = zone().contains(NSEvent.mouseLocation)
        if inside, !isInside {
            log.debug("arrastre llegó al notch")
            onEnterZone()
        }
        isInside = inside
    }
}
