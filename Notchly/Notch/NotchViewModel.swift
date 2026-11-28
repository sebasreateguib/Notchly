import SwiftUI

enum NotchState {
    case closed
    case open
}

/// Estado del notch y la coreografía de abrir y cerrar, como en Droppy:
/// - El contenido sale antes de que la forma se mueva y entra cuando ya casi llegó.
/// - Al cerrar con música, primero vuelve al notch desnudo y después salen las alas (`peek`).
@MainActor
@Observable
final class NotchViewModel {
    let music: MusicService
    let calendar: CalendarService

    var notchSize = CGSize(width: 185, height: 32)
    /// Columna de calendario a la derecha del reproductor (preferencia del menú).
    var showsCalendar = NotchSettings.showCalendarDefault
    private(set) var state: NotchState = .closed
    private(set) var isHovering = false
    private(set) var isContentVisible = false

    /// Alas visibles con el notch cerrado (hay una actividad en vivo, por ahora la música).
    private(set) var isPeekShown = false
    private(set) var isPeekContentVisible = false

    private var pending: Task<Void, Never>?
    private var peekTask: Task<Void, Never>?

    init(music: MusicService, calendar: CalendarService) {
        self.music = music
        self.calendar = calendar
    }

    /// Tamaño del cuerpo (sin contar las orejas de arriba).
    var bodySize: CGSize {
        switch state {
        case .open:
            return NotchGeometry.openSize(notchHeight: notchSize.height, showsCalendar: showsCalendar)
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

    func hoverChanged(_ hovering: Bool) {
        pending?.cancel()
        if hovering {
            withAnimation(NotchAnimation.hoverSwell) { isHovering = true }
            guard state == .closed else { return }
            pending = Task {
                try? await Task.sleep(for: NotchAnimation.hoverOpenDelay)
                guard !Task.isCancelled else { return }
                await open()
            }
        } else {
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
