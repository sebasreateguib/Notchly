import AppKit
import SwiftUI

enum NotchState {
    case closed
    case open
}

/// Áreas del notch abierto. Cada función tiene la suya; se cambia con los iconos de arriba o
/// deslizando dos dedos de lado en el trackpad.
///
/// Los iconos van a los dos lados del notch físico, como la Dynamic Island: el contenido fijo
/// (música, calendario) a la izquierda y las herramientas (shelf, después agentes) a la derecha.
enum NotchTab: Int, CaseIterable, Identifiable {
    case music
    case calendar
    case shelf

    var id: Int { rawValue }

    var symbol: String {
        switch self {
        case .music: "music.note"
        case .calendar: "calendar"
        case .shelf: "tray.full"
        }
    }

    enum Side { case left, right }

    var side: Side {
        switch self {
        case .music, .calendar: .left
        case .shelf: .right
        }
    }
}

/// Estado del notch y la coreografía de abrir y cerrar, como en Droppy:
/// - El contenido sale antes de que la forma se mueva y entra cuando ya casi llegó.
/// - Al cerrar con música, primero vuelve al notch desnudo y después salen las alas (`peek`).
@MainActor
@Observable
final class NotchViewModel {
    let music: MusicService
    let calendar: CalendarService
    let shelf: ShelfStore

    var notchSize = CGSize(width: 185, height: 32)
    /// Pestaña de calendario (preferencia del menú).
    var showsCalendar = NotchSettings.showCalendarDefault {
        didSet { if !showsCalendar, tab == .calendar { tab = .music } }
    }
    /// Área que se ve con el notch abierto.
    private(set) var tab: NotchTab = .music
    /// Hacia dónde fue el último cambio (1: a la derecha, -1: a la izquierda), para la transición.
    private(set) var tabDirection: CGFloat = 1
    /// Zona donde el deslizamiento lateral es de la vista y no cambia de pestaña (la rueda de días),
    /// en coordenadas de la ventana con el origen arriba a la izquierda.
    var swipeExclusionFrame: CGRect = .null
    private(set) var state: NotchState = .closed
    private(set) var isHovering = false
    private(set) var isContentVisible = false

    /// Alas visibles con el notch cerrado (hay una actividad en vivo, por ahora la música).
    private(set) var isPeekShown = false
    private(set) var isPeekContentVisible = false

    private var pending: Task<Void, Never>?
    private var peekTask: Task<Void, Never>?

    init(music: MusicService, calendar: CalendarService, shelf: ShelfStore) {
        self.music = music
        self.calendar = calendar
        self.shelf = shelf
    }

    /// Tamaño del cuerpo (sin contar las orejas de arriba).
    var bodySize: CGSize {
        switch state {
        case .open:
            return NotchGeometry.openSize(notchHeight: notchSize.height)
        case .closed:
            let wings = isPeekShown ? 2 * NotchGeometry.peekWingWidth : 0
            let growth = isHovering ? NotchGeometry.hoverGrowth : .zero
            return CGSize(width: notchSize.width + wings + growth.width,
                          height: notchSize.height + growth.height)
        }
    }

    var radii: (top: CGFloat, bottom: CGFloat) {
        state == .open ? NotchGeometry.openRadii : NotchGeometry.closedRadii
    }

    // MARK: - Pestañas

    /// Áreas con icono. El shelf está siempre, aunque esté vacío (para ir a soltar algo).
    /// Los agentes, cuando lleguen, solo aparecerán con una sesión activa.
    var tabs: [NotchTab] {
        NotchTab.allCases.filter { $0 != .calendar || showsCalendar }
    }

    func tabs(on side: NotchTab.Side) -> [NotchTab] {
        tabs.filter { $0.side == side }
    }

    func select(_ newTab: NotchTab) {
        guard newTab != tab, tabs.contains(newTab) else { return }
        tabDirection = newTab.rawValue > tab.rawValue ? 1 : -1
        withAnimation(NotchAnimation.tabSwitch) { tab = newTab }
    }

    /// Pasa a la pestaña de al lado (1: siguiente, -1: anterior).
    func step(_ offset: Int) {
        guard let index = tabs.firstIndex(of: tab), tabs.indices.contains(index + offset) else { return }
        select(tabs[index + offset])
    }

    // MARK: - Arrastrar archivos al shelf

    /// Hay un archivo arrastrándose que abrió el notch: no se cierra aunque el cursor salga.
    private(set) var isFileDragActive = false

    /// Llegaste al notch arrastrando un archivo: se abre directo en el shelf.
    func fileDragEnteredNotch() {
        isFileDragActive = true
        pending?.cancel()
        if state == .closed {
            tabDirection = 1
            tab = .shelf
            if NotchSettings.haptics {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            }
            pending = Task { await open() }
        } else {
            select(.shelf)
        }
    }

    /// Soltaste el archivo (en el notch o en otra parte). Queda abierto un momento para ver lo que
    /// se agregó y se cierra, salvo que muevas el cursor sobre el notch.
    func fileDragEnded() {
        guard isFileDragActive else { return }
        isFileDragActive = false
        isPointerInside = false
        pending?.cancel()
        pending = Task {
            try? await Task.sleep(for: .milliseconds(1500))
            guard !Task.isCancelled, !isPointerInside else { return }
            await close()
        }
    }

    // MARK: - Actividad en vivo (alas)

    /// Lo llama la vista cuando la música empieza o deja de sonar.
    func liveActivityChanged(_ active: Bool) {
        guard state == .closed else { return }  // al cerrar se decide en `close()`
        peekTask?.cancel()
        if active {
            showPeek()
        } else {
            withAnimation(NotchAnimation.contentOut) { isPeekContentVisible = false }
            withAnimation(NotchAnimation.peek) { isPeekShown = false }
        }
    }

    private func showPeek() {
        withAnimation(NotchAnimation.peek) { isPeekShown = true }
        // El contenido de las alas entra mientras crecen, difuminado y enfocándose.
        withAnimation(NotchAnimation.peek.delay(0.06)) { isPeekContentVisible = true }
    }

    // MARK: - Hover, abrir y cerrar

    /// Si el cursor está en la zona que abre o mantiene abierto el notch.
    private var isPointerInside = false

    /// La vista lo llama en cada movimiento del cursor; solo se actúa cuando entra o sale de la zona.
    func pointerMoved(inside: Bool) {
        guard inside != isPointerInside else { return }
        isPointerInside = inside
        hoverChanged(inside)
    }

    func hoverChanged(_ hovering: Bool) {
        pending?.cancel()
        if hovering {
            withAnimation(NotchAnimation.hoverSwell) { isHovering = true }
            guard state == .closed else { return }
            // Toque en el trackpad apenas el cursor llega al notch (no al terminar de abrirse),
            // como boring.notch. Solo con el notch cerrado.
            if NotchSettings.haptics {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            }
            pending = Task {
                try? await Task.sleep(for: NotchAnimation.hoverOpenDelay)
                guard !Task.isCancelled else { return }
                await open()
            }
        } else {
            // Arrastrando un archivo, el cursor "sale" del notch aunque siga encima: no se cierra.
            guard !isFileDragActive else { return }
            pending = Task {
                try? await Task.sleep(for: NotchAnimation.hoverCloseDelay)
                guard !Task.isCancelled else { return }
                await close()
            }
        }
    }

    func open() async {
        guard state == .closed else { return }
        peekTask?.cancel()
        // El contenido de las alas se va primero; la forma crece vacía.
        withAnimation(NotchAnimation.contentOut) { isPeekContentVisible = false }
        withAnimation(NotchAnimation.open) {
            state = .open
            isPeekShown = false
        }
        try? await Task.sleep(for: NotchAnimation.contentInDelay)
        guard !Task.isCancelled, state == .open else { return }
        withAnimation(NotchAnimation.contentIn) { isContentVisible = true }
    }

    func close() async {
        withAnimation(NotchAnimation.contentOut) { isContentVisible = false }
        try? await Task.sleep(for: .milliseconds(40))
        guard !Task.isCancelled else { return }
        // Primera etapa: vuelve al notch físico desnudo.
        withAnimation(NotchAnimation.close) {
            state = .closed
            isHovering = false
        }
        // Segunda etapa: si hay música, le salen las alas.
        guard music.showsLiveActivity else { return }
        peekTask = Task {
            try? await Task.sleep(for: NotchAnimation.peekAfterCloseDelay)
            guard !Task.isCancelled, state == .closed else { return }
            showPeek()
        }
    }
}
