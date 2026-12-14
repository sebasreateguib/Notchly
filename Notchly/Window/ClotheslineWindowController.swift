import AppKit
import SwiftUI

// Adaptado de Tendedero (MIT), de Alejandro Buján: https://github.com/alejandrobujan/tendedero
// Copyright (c) 2026 Alejandro Buján. Licencia completa en ThirdPartyLicenses/Tendedero-MIT.txt.

/// El tendedero, en uno de dos estilos (Ajustes → Clothesline → Style):
/// - Cable (`.wire`): una columna junto al borde derecho de la pantalla, de la barra de menús para abajo.
/// - Cuerda (`.rope`): como Tendedero, una cuerda de borde a borde de la pantalla justo debajo de la
///   barra de menús, con las piezas en fila en el medio.
///
/// El cable entra cuando el puntero descansa contra el borde derecho de la pantalla (en la mitad de
/// arriba); la cuerda baja cuando descansa en la barra de menús junto al notch (no sobre él). Los dos
/// se van cuando el puntero se aleja; la cuerda también con un clic en la barra de menús.
@MainActor
final class ClotheslineWindowController {
    let store = ClotheslineStore()

    /// El mismo Space privado del notch. Con `.canJoinAllSpaces` solo, tras horas encendida macOS dejaba
    /// el panel atado a escritorios viejos: al salir se pintaba en otro Space y el tendedero no aparecía.
    private let space: NotchSpace

    private var panel: ClotheslinePanel?
    private var screenshots: ScreenshotWatcher?
    private var clipboard: ClipboardWatcher?
    private var timer: Timer?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var hoverSince: Date?
    /// Con la cuerda: dónde empezó a descansar el puntero (si se mueve, vuelve a contar).
    private var restingAt: CGPoint?
    /// La guardaste con un clic en la barra de menús: no vuelve a bajar hasta que el puntero salga de la
    /// zona junto al notch.
    private var needsRearm = false
    private var awaySince: Date?
    /// Al colgarse una captura, el tendedero entra solo un momento para mostrarla.
    private var peekUntil: Date?
    private var orderOutTask: Task<Void, Never>?

    private static let revealDelay: TimeInterval = 0.25
    /// La cuerda espera un poco más: la barra de menús se cruza a menudo.
    private static let ropeRevealDelay: TimeInterval = 0.3
    /// Cuánto puede moverse el puntero y seguir contando como quieto.
    private static let stillness: CGFloat = 6
    private static let retractDelay: TimeInterval = 0.5
    private static let peekDuration: TimeInterval = 2.5
    /// Lo que tarda el tendedero en entrar, antes de colgar la captura nueva.
    private static let hangAfterReveal: TimeInterval = 0.45
    /// Capturas esperando a que el tendedero termine de entrar.
    private var pendingHangs = 0

    init(space: NotchSpace) {
        self.space = space
    }

    func start() {
        let panel = ClotheslinePanel()
        let hosting = NSHostingView(rootView: ClotheslineView(store: store))
        panel.contentView = hosting
        self.panel = panel
        store.style = NotchSettings.clotheslineStyle
        reposition()

        clipboard = ClipboardWatcher { [weak self] text in
            self?.store.hangText(text, notes: NotchSettings.clotheslineNotes, links: NotchSettings.clotheslineLinks)
        }
        applySettings()

        observe(NotificationCenter.default, UserDefaults.didChangeNotification) { $0.applySettings() }
        observe(NotificationCenter.default, NSApplication.didChangeScreenParametersNotification) { $0.reposition() }
        // macOS puede volver a meter la ventana en los escritorios (al crear uno de pantalla completa,
        // por ejemplo): se corrige en cada cambio, igual que el notch.
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.activeSpaceDidChangeNotification) {
            guard let panel = $0.panel, panel.isVisible else { return }
            $0.space.moveExclusively(panel)
        }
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
        if let panel { space.remove(panel) }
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
        let style = NotchSettings.clotheslineStyle
        if store.style != style {
            hide()
            store.style = style
            reposition()
        }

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
                    self?.hangAndShow(url)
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
            let rope = store.style == .rope
            let inTrigger = rope
                ? revealRects(on: screen).contains { $0.contains(mouse) }
                : isAtRightEdge(mouse, on: screen)
            guard inTrigger, !needsRearm else {
                if !inTrigger { needsRearm = false }
                hoverSince = nil
                restingAt = nil
                return
            }
            // La cuerda pide que el puntero descanse: pasar por la barra de menús camino a un icono no
            // la baja.
            if rope, let anchor = restingAt, hypot(mouse.x - anchor.x, mouse.y - anchor.y) > Self.stillness {
                hoverSince = nil
            }
            if hoverSince == nil { restingAt = mouse }
            let since = hoverSince ?? now
            hoverSince = since
            if now.timeIntervalSince(since) >= (rope ? Self.ropeRevealDelay : Self.revealDelay) { reveal() }
            return
        }

        let pressed = NSEvent.pressedMouseButtons != 0
        // Con la cuerda, un clic en la barra de menús la guarda (como en Tendedero). Arrastrando una
        // pieza no: el notch está en la barra de menús, y llevarle una pieza guardaba la cuerda a medio
        // arrastre.
        if store.style == .rope, pressed, store.draggingID == nil,
           mouse.y >= screen.frame.maxY - menuBarHeight(screen) {
            hide()
            needsRearm = true
            return
        }
        if !pressed, store.draggingID != nil { store.draggingID = nil }
        if store.style == .rope, store.draggingID == nil {
            let target = ropeFrame(on: screen, falling: !store.fallingIDs.isEmpty)
            if panel.frame != target { panel.setFrame(target, display: true) }
        }

        // Los clics solo los toma la ventana encima de una tarjeta; el resto pasa a las apps de abajo.
        // Mientras se arrastra una tarjeta no se toca: la ventana es la que lleva el arrastre. Y solo
        // se asigna si cambia, para no llamar al servidor de ventanas 30 veces por segundo.
        if store.draggingID == nil {
            let local = CGPoint(x: mouse.x - panel.frame.minX, y: panel.frame.maxY - mouse.y)
            let ignores = !store.hitRects.values.contains { $0.contains(local) }
            if panel.ignoresMouseEvents != ignores { panel.ignoresMouseEvents = ignores }
        }

        let peeking = (peekUntil.map { now < $0 } ?? false) || pendingHangs > 0
        // Arrastrando una tarjeta o con su menú abierto, el puntero puede salir sin querer esconderlo.
        let busy = pressed || RunLoop.main.currentMode == .eventTracking
        let overNotch = store.style == .rope && notchRect(on: screen).contains(mouse)
        if (zone(on: screen, panel: panel).contains(mouse) && !overNotch) || peeking || busy {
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
        // Al volver a mostrarse, macOS la mete otra vez en los escritorios que tenía: hay que fijarla
        // en el Space privado, que siempre está a la vista (ver NotchSpace).
        space.moveExclusively(panel)
        store.isRevealed = true
    }

    private func hide() {
        hoverSince = nil
        awaySince = nil
        peekUntil = nil
        guard store.isRevealed else { return }
        store.isRevealed = false
        panel?.ignoresMouseEvents = true
        orderOutTask?.cancel()
        orderOutTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, let self, !self.store.isRevealed else { return }
            self.panel?.orderOut(nil)
        }
    }

    /// Una captura nueva: si el tendedero está guardado, primero sale con lo que ya tenía y, cuando
    /// terminó de entrar, la captura se cuelga (cae sobre la cuerda y se mece). Al revés, la pieza nueva
    /// aparecía sola en el aire antes que la cuerda.
    private func hangAndShow(_ url: URL) {
        guard NotchSettings.clothesline, !store.isRevealed, !store.items.isEmpty else {
            store.hangScreenshot(url)
            peek()
            return
        }
        pendingHangs += 1
        peek()
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.hangAfterReveal))
            guard let self else { return }
            self.pendingHangs -= 1
            self.store.hangScreenshot(url)
            // Que se vea un rato la que acaba de colgarse.
            self.peekUntil = Date().addingTimeInterval(Self.peekDuration)
        }
    }

    private func peek() {
        guard NotchSettings.clothesline else { return }
        peekUntil = Date().addingTimeInterval(Self.peekDuration)
        reveal()
    }

    /// Lo que mide, desde la barra de menús, el tramo del borde derecho que despliega el tendedero: arriba,
    /// donde nace el cable. No crece con las tarjetas: con la columna llena ocuparía casi todo el borde.
    private static let revealZoneHeight: CGFloat = 360

    /// Con la cuerda: lo que se deja a cada lado del notch físico para sus alas, que no bajan la cuerda.
    private static let notchClearance: CGFloat = 36

    /// El notch físico con sus alas, en la barra de menús.
    private func notchRect(on screen: NSScreen) -> CGRect {
        let frame = screen.frame
        let bar = menuBarHeight(screen)
        let width = NotchGeometry.notchSize(on: screen).width + 2 * Self.notchClearance
        return CGRect(x: frame.midX - width / 2, y: frame.maxY - bar, width: width, height: bar + 1)
    }

    /// Donde descansar el puntero baja la cuerda: el tercio del medio de la barra de menús, sin el notch
    /// ni sus alas (el `.middle` de Tendedero).
    private func revealRects(on screen: NSScreen) -> [CGRect] {
        let frame = screen.frame
        let bar = menuBarHeight(screen)
        let middle = CGRect(x: frame.midX - frame.width / 6, y: frame.maxY - bar, width: frame.width / 3, height: bar + 1)
        let notch = notchRect(on: screen)
        return [CGRect(x: middle.minX, y: middle.minY, width: notch.minX - middle.minX, height: middle.height),
                CGRect(x: notch.maxX, y: middle.minY, width: middle.maxX - notch.maxX, height: middle.height)]
            .filter { $0.width > 0 }
    }

    /// El tramo de arriba del borde derecho, sin la barra de menús (ahí están los iconos y el Centro de
    /// control).
    private func isAtRightEdge(_ point: CGPoint, on screen: NSScreen) -> Bool {
        let top = screen.frame.maxY - menuBarHeight(screen)
        return point.x >= screen.frame.maxX - 2
            && point.y >= top - Self.revealZoneHeight
            && point.y < top
    }

    /// Donde el puntero mantiene el tendedero a la vista: la columna hasta la última tarjeta, las tarjetas
    /// y el tramo del borde por donde entró. Debajo de las tarjetas ya no lo sostiene.
    private func zone(on screen: NSScreen, panel: NSPanel) -> CGRect {
        let frame = screen.frame
        let top = frame.maxY - menuBarHeight(screen)
        let edge = CGRect(x: frame.maxX - 40, y: top - Self.revealZoneHeight, width: 41, height: Self.revealZoneHeight)
        if store.style == .rope {
            // De las zonas junto al notch hasta las piezas, y un margen alrededor de ellas. El notch
            // mismo no: si el puntero va hacia él, la cuerda se guarda y el notch se abre.
            let triggers = revealRects(on: screen).reduce(CGRect.null) { $0.union($1) }
            let cards = cardsFrame(panel: panel)
            let band = CGRect(x: panel.frame.minX, y: panel.frame.maxY - RopeLayout.windowHeight,
                              width: panel.frame.width, height: RopeLayout.windowHeight)
            return triggers.union(cards.isNull ? band : cards).insetBy(dx: -30, dy: -30)
        }
        let heights = store.visibleItems.map(ClotheslineLayout.cardHeight)
        let cardsHeight = min(panel.frame.height, ClotheslineLayout.stack(heights).end + 20)
        let column = CGRect(x: frame.maxX - ClotheslineLayout.columnWidth - 20, y: panel.frame.maxY - cardsHeight,
                            width: ClotheslineLayout.columnWidth + 20, height: cardsHeight)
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

    /// La cuerda va de borde a borde, justo debajo de la barra de menús, y solo ocupa su franja: una
    /// ventana más alta taparía la pantalla mientras se arrastra una pieza, y el arrastre no llegaría a
    /// las apps de abajo. Mientras cae una pieza crece hasta abajo de la pantalla, para que no se corte.
    private func ropeFrame(on screen: NSScreen, falling: Bool) -> NSRect {
        let frame = screen.frame
        let top = frame.maxY - menuBarHeight(screen)
        let bottom = falling ? screen.visibleFrame.minY : top - RopeLayout.windowHeight
        return NSRect(x: frame.minX, y: bottom, width: frame.width, height: top - bottom)
    }

    private func reposition() {
        guard let panel, let screen = Self.preferredScreen() else { return }
        let frame = screen.frame
        if store.style == .rope {
            panel.setFrame(ropeFrame(on: screen, falling: !store.fallingIDs.isEmpty), display: false)
            store.columnCapacity = RopeLayout.capacity(width: frame.width)
            return
        }
        // Cuelga desde donde termina la barra de menús hasta abajo de la pantalla.
        let height = frame.maxY - menuBarHeight(screen) - screen.visibleFrame.minY
        panel.setFrame(NSRect(x: frame.maxX - ClotheslineLayout.columnWidth, y: screen.visibleFrame.minY,
                              width: ClotheslineLayout.columnWidth, height: height), display: false)
        // Cuántas caben en el hilo; a la vista van como mucho `visibleLimit`.
        store.columnCapacity = ClotheslineLayout.perColumn(height: height)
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
