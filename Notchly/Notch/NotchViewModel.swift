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
    case agents

    var id: Int { rawValue }

    var symbol: String {
        switch self {
        case .music: "music.note"
        case .calendar: "calendar"
        case .shelf: "tray.full"
        case .agents: "brain"
        }
    }

    enum Side { case left, right }

    var side: Side {
        switch self {
        case .music, .calendar: .left
        case .shelf, .agents: .right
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
    let agents: AgentSessionStore

    var notchSize = CGSize(width: 185, height: 32)
    /// Pestaña de calendario (preferencia del menú).
    var showsCalendar = NotchSettings.showCalendarDefault {
        didSet { if !showsCalendar, tab == .calendar { tab = .music } }
    }
    /// Área que se ve con el notch abierto.
    private(set) var tab: NotchTab = .music
    /// La última área que elegiste tú (con los iconos o deslizando). Los avisos y las actividades en
    /// vivo cambian `tab` sin tocar esta.
    private var chosenTab: NotchTab = .music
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

    init(music: MusicService, calendar: CalendarService, shelf: ShelfStore, agents: AgentSessionStore) {
        self.music = music
        self.calendar = calendar
        self.shelf = shelf
        self.agents = agents
        agents.onAlert = { [weak self] alert in
            self?.presentAlert(alert)
            self?.rippleIfNeeded(for: alert)
        }
        agents.onAlertResolved = { [weak self] _ in self?.alertResolved() }
        agents.onAlertDismissed = { [weak self] in self?.scheduleAlertClose(after: .milliseconds(300), force: true) }
    }

    /// Hay algo en vivo para las alas del notch cerrado: música o un agente trabajando.
    var hasLiveActivity: Bool {
        music.showsLiveActivity || agents.isActive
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
    /// Los agentes solo aparecen con una sesión abierta (o mientras estás en su área).
    var tabs: [NotchTab] {
        NotchTab.allCases.filter { tab in
            switch tab {
            case .music, .shelf: true
            case .calendar: showsCalendar
            case .agents: agents.hasSessions || self.tab == .agents
            }
        }
    }

    func tabs(on side: NotchTab.Side) -> [NotchTab] {
        tabs.filter { $0.side == side }
    }

    func select(_ newTab: NotchTab) {
        guard tabs.contains(newTab) else { return }
        chosenTab = newTab
        show(newTab)
    }

    /// Cambia de área sin que cuente como elegida por ti.
    private func show(_ newTab: NotchTab) {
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

    // MARK: - Avisos de agentes

    /// El notch se abrió solo por un aviso, no porque pasaste el cursor.
    private(set) var isOpenedByAlert = false
    /// Cierre automático del aviso (aparte de `pending`, para no cortar una apertura a medias).
    private var alertTask: Task<Void, Never>?
    /// Cuánto queda abierto un aviso que no pide nada.
    private static let alertDuration: Duration = .seconds(5)

    /// El agente terminó, falló o te necesita: el notch se abre solo en el área de agentes.
    /// - Terminó o falló: se cierra a los 5 s, salvo que tengas el cursor encima.
    /// - Te necesita: queda abierto hasta que respondas (o pases el cursor y lo saques).
    /// - Si lo abriste tú, no te cambia de área: solo suena.
    private func presentAlert(_ alert: AgentAlert) {
        guard NotchSettings.agentAlertEnabled(alert.kind) else { return }
        if NotchSettings.agentAlertSound, let sound = NSSound(named: Self.soundName(alert.kind)) {
            sound.volume = 0.6
            sound.play()
        }
        if NotchSettings.haptics {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        }
        guard !isFileDragActive else { return }

        switch state {
        case .closed:
            tabDirection = tab.rawValue < NotchTab.agents.rawValue ? 1 : -1
            tab = .agents
            isOpenedByAlert = true
            pending?.cancel()
            pending = Task { await open() }
        case .open:
            guard isOpenedByAlert else { return }
            show(.agents)
        }
        // Se muestra el agente que avisó (no otro que esté trabajando) mientras siga abierto.
        agents.focus(alert.sessionID)
        scheduleAlertClose(after: alert.kind == .waiting ? nil : Self.alertDuration)
    }

    /// Respondiste en la terminal (o se cerró la sesión): si el notch se abrió por el aviso, se cierra.
    private func alertResolved() {
        scheduleAlertClose(after: .milliseconds(800))
    }

    /// `nil`: no se cierra solo. `force`: se cierra aunque alguna sesión siga esperando (elegiste
    /// contestar en la terminal).
    private func scheduleAlertClose(after delay: Duration?, force: Bool = false) {
        alertTask?.cancel()
        guard let delay else { return }
        alertTask = Task {
            try? await Task.sleep(for: delay)
            // Otra sesión te sigue esperando: queda abierto para ella.
            guard !Task.isCancelled, state == .open else { return }
            if !force {
                guard isOpenedByAlert, !isPointerInside, !agents.isWaiting else { return }
            }
            await close()
        }
    }

    private static func soundName(_ kind: AgentAlert.Kind) -> NSSound.Name {
        switch kind {
        case .done: "Glass"
        case .error: "Basso"
        case .waiting: "Tink"
        }
    }

    // MARK: - Efectos de luz (NotchEffectsView)

    /// Ondas que salen del notch en este momento.
    private(set) var ripples: [NotchRipple] = []

    /// El borde de luz: mientras un agente trabaja (en su color) o te necesita (amarillo, latiendo).
    /// Solo con el notch cerrado.
    var edgeGlow: NotchEdgeGlow? {
        guard NotchSettings.edgeGlowEnabled, state == .closed, agents.isActive, let session = agents.current else { return nil }
        if session.state == .waiting { return NotchEdgeGlow(color: .yellow, pulses: true) }
        return NotchEdgeGlow(color: session.agent.color, pulses: false)
    }

    /// Al terminar una tarea: una onda en el color del agente. Si falló, en rojo.
    private func rippleIfNeeded(for alert: AgentAlert) {
        guard NotchSettings.rippleEnabled, alert.kind != .waiting else { return }
        let color = alert.kind == .error ? Color.red : (agents.sessions[alert.sessionID]?.agent.color ?? .white)
        let ripple = NotchRipple(color: color)
        ripples.append(ripple)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(NotchRipple.duration + 0.3))
            self?.ripples.removeAll { $0.id == ripple.id }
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
            // Llegaste al aviso con el cursor: desde ahora es un notch abierto normal.
            alertTask?.cancel()
            isOpenedByAlert = false
            withAnimation(NotchAnimation.hoverSwell) { isHovering = true }
            // Abierto pero vacío (no debería pasar, pero si pasa, se arregla al pasar el cursor).
            if state == .open, !isContentVisible, !isRevealPending {
                withAnimation(NotchAnimation.contentIn) { isContentVisible = true }
            }
            guard state == .closed else { return }
            // Toque en el trackpad apenas el cursor llega al notch (no al terminar de abrirse),
            // como boring.notch. Solo con el notch cerrado.
            if NotchSettings.haptics {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            }
            pending = Task {
                try? await Task.sleep(for: NotchAnimation.hoverOpenDelay)
                guard !Task.isCancelled else { return }
                // Se abre en el área de lo que está en vivo en las alas. El contenido está oculto,
                // así que el cambio no se anima.
                let target = openingTab
                if target != tab, tabs.contains(target) {
                    tabDirection = tab.rawValue < target.rawValue ? 1 : -1
                    tab = target
                }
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

    /// Dónde se abre el notch al pasar el cursor: lo que está en vivo en las alas (el agente
    /// trabajando o esperándote, si no la música sonando); sin nada en vivo, la última área que elegiste.
    private var openingTab: NotchTab {
        if agents.isActive { return .agents }
        if music.showsLiveActivity { return .music }
        return tabs.contains(chosenTab) ? chosenTab : .music
    }

    /// Cuenta cada apertura y cada cierre. Una tarea vieja que termina tarde no toca el notch si
    /// después empezó otra.
    private var transition = 0
    /// Ya se abrió y el contenido está por entrar.
    private var isRevealPending = false

    func open() async {
        guard state == .closed else { return }
        peekTask?.cancel()
        transition += 1
        let current = transition
        // El contenido de las alas se va primero; la forma crece vacía.
        withAnimation(NotchAnimation.contentOut) { isPeekContentVisible = false }
        withAnimation(NotchAnimation.open) {
            state = .open
            isPeekShown = false
        }
        // El contenido entra en una tarea aparte: si la que abrió se cancela a mitad de camino (por
        // ejemplo, pasas el cursor mientras un aviso lo abre), la forma ya creció y el contenido
        // igual tiene que aparecer. No aparece solo si después empezó un cierre.
        isRevealPending = true
        Task { [weak self] in
            try? await Task.sleep(for: NotchAnimation.contentInDelay)
            guard let self, self.transition == current, self.state == .open else { return }
            self.isRevealPending = false
            withAnimation(NotchAnimation.contentIn) { self.isContentVisible = true }
        }
    }

    func close() async {
        transition += 1
        isRevealPending = false
        withAnimation(NotchAnimation.contentOut) { isContentVisible = false }
        try? await Task.sleep(for: .milliseconds(40))
        guard !Task.isCancelled else {
            // Volviste con el cursor antes de que se achicara: queda abierto, con su contenido.
            if state == .open { withAnimation(NotchAnimation.contentIn) { isContentVisible = true } }
            return
        }
        // Primera etapa: vuelve al notch físico desnudo.
        withAnimation(NotchAnimation.close) {
            state = .closed
            isHovering = false
        }
        isOpenedByAlert = false
        agents.clearFocus()
        // Segunda etapa: si hay música, le salen las alas.
        guard hasLiveActivity else { return }
        peekTask = Task {
            try? await Task.sleep(for: NotchAnimation.peekAfterCloseDelay)
            guard !Task.isCancelled, state == .closed else { return }
            showPeek()
        }
    }
}
