import AppKit
import SwiftUI

// Adaptado de Tendedero (MIT), de Alejandro Buján: https://github.com/alejandrobujan/tendedero
// Copyright (c) 2026 Alejandro Buján. Licencia completa en ThirdPartyLicenses/Tendedero-MIT.txt.

/// El tendedero: una columna junto al borde derecho de la pantalla, de la barra de menús para abajo.
///
/// Entra cuando el puntero descansa contra el borde derecho de la pantalla (en la mitad de arriba)
/// y sale cuando el puntero se va. Queda lejos del notch, así nunca se esconde detrás de él.
@MainActor
final class ClotheslineWindowController {
    let store = ClotheslineStore()

    private var panel: ClotheslinePanel?
    private var screenshots: ScreenshotWatcher?
    private var clipboard: ClipboardWatcher?
    private var timer: Timer?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var hoverSince: Date?
    private var awaySince: Date?
    /// Desde cuándo el puntero está fuera de la pila desplegada.
    private var outsidePileSince: Date?
    /// Al colgarse una captura, el tendedero entra solo un momento para mostrarla.
    private var peekUntil: Date?
    private var orderOutTask: Task<Void, Never>?

    private static let revealDelay: TimeInterval = 0.25
    private static let retractDelay: TimeInterval = 0.5
    private static let peekDuration: TimeInterval = 2.5

    func start() {
        let panel = ClotheslinePanel()
        let hosting = NSHostingView(rootView: ClotheslineView(store: store))
        panel.contentView = hosting
        self.panel = panel
        reposition()

        clipboard = ClipboardWatcher { [weak self] text in
            self?.store.hangText(text, notes: NotchSettings.clotheslineNotes, links: NotchSettings.clotheslineLinks)
        }
        applySettings()

        observe(NotificationCenter.default, UserDefaults.didChangeNotification) { $0.applySettings() }
        observe(NotificationCenter.default, NSApplication.didChangeScreenParametersNotification) { $0.reposition() }
        observe(NotificationCenter.default, NotchSettings.screenshotsTrashedNotification) {
            $0.store.removeScreenshots(in: ScreenshotInbox.folder)
        }
        observe(NotificationCenter.default, NotchSettings.copiedTextsDeletedNotification) {
            $0.store.removeTexts()
        }

        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func tearDown() {
        timer?.invalidate()
        timer = nil
        for (center, observer) in observers { center.removeObserver(observer) }
        observers = []
        screenshots?.stop()
        clipboard?.stop()
        // macOS vuelve a guardar las capturas donde las guardaba antes de Notchly.
        ScreenshotInbox.restore()
        panel?.orderOut(nil)
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name,
                         _ action: @escaping @MainActor @Sendable (ClotheslineWindowController) -> Void) {
        let observer = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                action(self)
            }
        }
        observers.append((center, observer))
    }

    // MARK: - Ajustes

    /// Se llama con cada cambio de UserDefaults: todo lo de aquí no hace nada si ya está como debe.
    private func applySettings() {
        let appearance = NotchSettings.clotheslineAppearance.nsAppearance
        if panel?.appearance?.name != appearance?.name { panel?.appearance = appearance }

        if NotchSettings.clotheslineInbox {
            if !ScreenshotInbox.isApplied { ScreenshotInbox.apply() }
        } else {
            ScreenshotInbox.restore()
        }

        if NotchSettings.clotheslineScreenshots {
            let folder = NotchSettings.clotheslineInbox ? ScreenshotInbox.folder : ScreenshotWatcher.screenshotFolder()
            if screenshots?.folder.standardizedFileURL != folder.standardizedFileURL {
                screenshots?.stop()
                let watcher = ScreenshotWatcher(folder: folder) { [weak self] url in
                    self?.store.hangScreenshot(url)
                    self?.peek()
                }
                watcher.start()
                screenshots = watcher
            }
        } else {
            screenshots?.stop()
            screenshots = nil
        }

        if NotchSettings.clotheslineNotes || NotchSettings.clotheslineLinks {
            clipboard?.start()
        } else {
            clipboard?.stop()
        }

        if !NotchSettings.clothesline { hide() }
    }

    // MARK: - Mostrar y esconder

    private func tick() {
        guard NotchSettings.clothesline, let panel, let screen = Self.preferredScreen() else { return }
        let mouse = NSEvent.mouseLocation
        let now = Date()

        if store.items.isEmpty {
            hoverSince = nil
            peekUntil = nil
            if store.isRevealed { hide() }
            return
        }

        guard store.isRevealed else {
            guard isAtRightEdge(mouse, on: screen) else {
                hoverSince = nil
                return
            }
            let since = hoverSince ?? now
            hoverSince = since
            if now.timeIntervalSince(since) >= Self.revealDelay { reveal() }
            return
        }

        // Los clics solo los toma la ventana encima de una tarjeta; el resto pasa a las apps de abajo.
        let local = CGPoint(x: mouse.x - panel.frame.minX, y: panel.frame.maxY - mouse.y)
        panel.ignoresMouseEvents = !store.hitRects.values.contains { $0.contains(local) }

        // La pila desplegada se vuelve a plegar cuando el puntero se aleja de las tarjetas.
        if store.isPileExpanded {
            if cardsFrame(panel: panel).insetBy(dx: -30, dy: -30).contains(mouse) {
                outsidePileSince = nil
            } else {
                let since = outsidePileSince ?? now
                outsidePileSince = since
                if now.timeIntervalSince(since) >= Self.retractDelay {
                    store.isPileExpanded = false
                    outsidePileSince = nil
                }
            }
        }

        let peeking = peekUntil.map { now < $0 } ?? false
        // Arrastrando una tarjeta o con su menú abierto, el puntero puede salir sin querer esconderlo.
        let busy = NSEvent.pressedMouseButtons != 0 || RunLoop.main.currentMode == .eventTracking
        if zone(on: screen, panel: panel).contains(mouse) || peeking || busy {
            awaySince = nil
        } else {
            let since = awaySince ?? now
            awaySince = since
            if now.timeIntervalSince(since) >= Self.retractDelay { hide() }
        }
    }

    private func reveal() {
        guard let panel else { return }
        orderOutTask?.cancel()
        hoverSince = nil
        awaySince = nil
        panel.orderFrontRegardless()
        store.isRevealed = true
    }

    private func hide() {
        hoverSince = nil
        awaySince = nil
        peekUntil = nil
        guard store.isRevealed else { return }
        store.isPileExpanded = false
        outsidePileSince = nil
        store.isRevealed = false
        panel?.ignoresMouseEvents = true
        orderOutTask?.cancel()
        orderOutTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, let self, !self.store.isRevealed else { return }
            self.panel?.orderOut(nil)
        }
    }

    private func peek() {
        guard NotchSettings.clothesline else { return }
        peekUntil = Date().addingTimeInterval(Self.peekDuration)
        reveal()
    }

    /// El borde derecho de la pantalla, en la mitad de arriba y sin la barra de menús (ahí están los
    /// iconos y el Centro de control).
    private func isAtRightEdge(_ point: CGPoint, on screen: NSScreen) -> Bool {
        let frame = screen.frame
        return point.x >= frame.maxX - 2
            && point.y >= frame.midY
            && point.y < frame.maxY - menuBarHeight(screen)
    }

    /// Donde el puntero mantiene el tendedero a la vista: la columna principal, las tarjetas (también
    /// las de la pila desplegada) y el borde por donde entró.
    private func zone(on screen: NSScreen, panel: NSPanel) -> CGRect {
        let frame = screen.frame
        let column = CGRect(x: frame.maxX - ClotheslineLayout.columnWidth - 20, y: panel.frame.minY,
                            width: ClotheslineLayout.columnWidth + 20, height: panel.frame.height)
        let edge = CGRect(x: frame.maxX - 40, y: frame.midY, width: 41, height: frame.maxY - frame.midY)
        return column.union(edge).union(cardsFrame(panel: panel).insetBy(dx: -40, dy: -40))
    }

    /// Todas las tarjetas a la vista, en coordenadas de pantalla.
    private func cardsFrame(panel: NSPanel) -> CGRect {
        store.hitRects.values.reduce(CGRect.null) { frame, rect in
            frame.union(CGRect(x: panel.frame.minX + rect.minX, y: panel.frame.maxY - rect.maxY,
                               width: rect.width, height: rect.height))
        }
    }

    // MARK: - Ventana

    private func reposition() {
        guard let panel, let screen = Self.preferredScreen() else { return }
        let frame = screen.frame
        // Cuelga desde donde termina la barra de menús hasta abajo de la pantalla.
        let height = frame.maxY - menuBarHeight(screen) - screen.visibleFrame.minY
        panel.setFrame(NSRect(x: frame.maxX - ClotheslineLayout.panelWidth, y: screen.visibleFrame.minY,
                              width: ClotheslineLayout.panelWidth, height: height), display: false)
        // El hilo principal deja su último lugar a la pila; los hilos extra se llenan enteros.
        let perColumn = ClotheslineLayout.perColumn(height: height)
        store.columnCapacity = perColumn
        store.capacity = min(ClotheslineStore.maxItems, perColumn - 1 + ClotheslineLayout.maxExtraColumns * perColumn)
    }

    private func menuBarHeight(_ screen: NSScreen) -> CGFloat {
        let height = screen.frame.maxY - screen.visibleFrame.maxY
        return height > 0 ? height : max(screen.safeAreaInsets.top, 24)
    }

    /// La pantalla con notch si hay una; si no, la principal (la misma que usa el notch).
    private static func preferredScreen() -> NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main
    }
}

/// Transparente, sin foco y en todos los escritorios. Ignora el puntero salvo encima de una tarjeta.
private final class ClotheslinePanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        // Por encima de las ventanas, por debajo del notch y sus luces.
        level = .mainMenu + 1
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Acciones de la carpeta de capturas, compartidas por el menú de la barra y Ajustes.
@MainActor
enum ClotheslineActions {
    /// Pregunta antes de mandar a la Papelera todas las capturas de la carpeta de Notchly.
    static func confirmDeleteAllScreenshots() {
        let count = ScreenshotInbox.screenshots().count
        NSApp.activate()
        let alert = NSAlert()
        guard count > 0 else {
            alert.messageText = "No Screenshots"
            alert.informativeText = "Notchly's screenshots folder is empty."
            alert.runModal()
            return
        }
        alert.messageText = count == 1 ? "Delete 1 screenshot?" : "Delete \(count) screenshots?"
        alert.informativeText = "All the screenshots in Notchly's folder will be moved to the Trash."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Move to Trash").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        ScreenshotInbox.trashAll()
        NotificationCenter.default.post(name: NotchSettings.screenshotsTrashedNotification, object: nil)
    }

    /// Pregunta antes de borrar todas las notas y links copiados. Son archivos de Notchly, no del usuario:
    /// no van a la Papelera, se borran.
    static func confirmDeleteAllCopiedTexts() {
        let files = ClotheslineFolders.noteFiles()
        NSApp.activate()
        let alert = NSAlert()
        guard !files.isEmpty else {
            alert.messageText = "No Copied Text"
            alert.informativeText = "Notchly hasn't saved any copied text."
            alert.runModal()
            return
        }
        alert.messageText = files.count == 1 ? "Delete 1 copied text?" : "Delete \(files.count) copied texts?"
        alert.informativeText = "The notes and links Notchly saved from what you copied will be deleted, and taken off the Clothesline. This can't be undone."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Delete").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        files.forEach { try? FileManager.default.removeItem(at: $0) }
        NotificationCenter.default.post(name: NotchSettings.copiedTextsDeletedNotification, object: nil)
    }
}
