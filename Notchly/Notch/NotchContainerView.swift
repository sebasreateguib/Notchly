import SwiftUI

/// Contenedor del notch: la forma negra animada y el contenido adentro.
/// Ocupa toda la ventana fija, pero solo la forma recibe el hover.
struct NotchContainerView: View {
    let model: NotchViewModel
    @AppStorage(NotchSettings.glassBottomKey) private var glassBottom = NotchSettings.glassBottomDefault
    @AppStorage(NotchSettings.showCalendarKey) private var showCalendar = NotchSettings.showCalendarDefault
    @AppStorage(NotchSettings.hideAllDayEventsKey) private var hideAllDayEvents = NotchSettings.hideAllDayEventsDefault
    @AppStorage(NotchSettings.lightModeKey) private var lightMode = NotchSettings.lightModeDefault
    /// Hay algo arrastrándose sobre el notch abierto.
    @State private var isDropTargeted = false
    /// Compartido por los dos grupos de iconos: la cápsula del elegido viaja de un lado al otro,
    /// pasando por detrás del notch físico.
    @Namespace private var tabNamespace

    var body: some View {
        let size = model.bodySize
        let radii = model.radii
        let openSize = NotchGeometry.openSize(notchHeight: model.notchSize.height, tab: model.tab)

        VStack(spacing: 0) {
            // Franja negra fuera de la pantalla que se superpone con el borde de arriba de la forma,
            // para que nunca se vea una línea entre el notch y el borde (ver NotchGeometry.topOverflow).
            // La parte que se mete en la forma es una copia exacta de la forma, recortada a sus primeras
            // filas: así también cubre las orejas, con su misma curva y sin agregarles esquinas.
            VStack(spacing: 0) {
                Rectangle()
                    .fill(.black)
                    .frame(height: NotchGeometry.topOverflow)
                NotchShape(topCornerRadius: radii.top, bottomCornerRadius: radii.bottom)
                    .fill(.black)
                    .frame(height: size.height)
                    .frame(height: NotchGeometry.topSeam, alignment: .top)
                    .clipped()
            }
            .frame(width: size.width + 2 * radii.top)
            .padding(.bottom, -NotchGeometry.topSeam)
            .zIndex(1)
            .allowsHitTesting(false)

            // El contenido va en overlays y no en un ZStack: un overlay nunca cambia el tamaño de la forma.
            // (En un ZStack, el reproductor abierto, aunque esté oculto, agrandaba el contenedor y
            // dejaba las alas fuera de la parte visible.)
            NotchBackground(
                shape: NotchShape(topCornerRadius: radii.top, bottomCornerRadius: radii.bottom),
                glass: glassBottom && (model.state == .open || model.isSystemHUDShown),
                isCompact: model.isCompactBackground
            )
            .overlay(alignment: .top) {
                // Contenido abierto con tamaño fijo: así no se reacomoda mientras la forma crece.
                openContent
                    .padding(NotchGeometry.openPadding(for: model.tab))
                    .padding(.top, model.notchSize.height)
                    .frame(width: openSize.width, height: openSize.height, alignment: .top)
                    .opacity(model.isContentVisible ? 1 : 0)
                    .blur(radius: model.isContentVisible ? 0 : NotchAnimation.contentBlur)
                    .allowsHitTesting(model.isContentVisible)
            }
            .overlay(alignment: .topLeading) {
                // Iconos de las áreas a los dos lados del notch físico (ver NotchTab.side).
                tabBar(.left)
                    .padding(.leading, radii.top + NotchGeometry.tabInset(for: model.tab))
            }
            .overlay(alignment: .topTrailing) {
                tabBar(.right)
                    .padding(.trailing, radii.top + NotchGeometry.tabInset(for: model.tab))
            }
            // Los iconos que aparecen o desaparecen (el calendario desde el menú) lo hacen animados.
            .animation(NotchAnimation.tabSwitch, value: model.tabs)
            .overlay(alignment: .top) {
                // Alas con el notch cerrado.
                NotchPeekView(music: model.music, agents: model.agents, level: model.wingLevel,
                              finished: model.unseenFinishes, wingWidth: model.wingWidth,
                              showsNotice: model.isNoticeShown)
                    .frame(width: size.width, height: model.notchSize.height)
                    .opacity(model.isPeekContentVisible && model.island == nil && !model.isSystemHUDShown ? 1 : 0)
                    // Se apagan de golpe antes de que baje la barra, y vuelven cuando ya se recogió.
                    .animation(model.isSystemHUDShown ? NotchAnimation.contentOut : NotchAnimation.wingsReturn,
                               value: model.isSystemHUDShown)
                    .blur(radius: model.isPeekContentVisible ? 0 : NotchAnimation.contentBlur)
                    .allowsHitTesting(false)
            }
            .overlay(alignment: .top) {
                systemHUD
            }
            .overlay(alignment: .top) {
                islandContent
            }
            .overlay(alignment: .top) {
                // Fila de la canción nueva, colgando bajo las alas: «♪ Título — Artista».
                trackBanner
                    .frame(width: size.width, height: NotchGeometry.trackBannerHeight)
                    .padding(.top, model.notchSize.height)
                    .opacity(model.isTrackBannerTextVisible ? 1 : 0)
                    .blur(radius: model.isTrackBannerTextVisible ? 0 : NotchAnimation.contentBlur)
                    .allowsHitTesting(false)
            }
            .overlay {
                // El filo gris de la cápsula y la tarjeta (la mitad de afuera la recorta la forma;
                // la franja de arriba lo tapa en el borde de la pantalla). El notch solo, sin filo:
                // tiene que fundirse con el físico.
                NotchShape(topCornerRadius: radii.top, bottomCornerRadius: radii.bottom)
                    .stroke(.white.opacity(0.11), lineWidth: 2)
                    .opacity(model.shownIsland == nil ? 0 : 1)
                    .allowsHitTesting(false)
            }
            .frame(width: size.width + 2 * radii.top, height: size.height)
            .clipShape(NotchShape(topCornerRadius: radii.top, bottomCornerRadius: radii.bottom))
            .shadow(color: .black.opacity(model.state == .open || model.isSystemHUDShown
                                          || model.shownIsland != nil ? 0.5 : 0),
                    radius: 8, y: 2)
            .overlay(alignment: .topTrailing) {
                // La bolita, a la derecha del cuerpo (las orejas de arriba no cuentan).
                agentBubble
                    .offset(x: bubbleSize - radii.top + Self.bubbleGap, y: (model.notchSize.height - bubbleSize) / 2)
            }
            .contentShape(NotchShape(topCornerRadius: radii.top, bottomCornerRadius: radii.bottom))
            // Soltar en cualquier parte del notch (abierto o todavía abriéndose, sobre el contenido o
            // sobre los iconos) lo guarda en el shelf.
            .onDrop(of: [.fileURL, .url, .plainText], isTargeted: $isDropTargeted) { providers in
                guard !model.shelf.isDraggingOut else { return false }
                model.select(.shelf)
                model.shelf.add(providers)
                return true
            }
            // Cerrado, solo abre el cursor sobre el notch físico (no las alas ni las orejas);
            // abierto, lo mantiene abierto todo el cuerpo.
            .onContinuousHover { phase in
                switch phase {
                case .active(let point):
                    model.pointerMoved(inside: hoverZone(size: size, radii: radii).contains(point))
                case .ended:
                    model.pointerMoved(inside: false)
                }
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onChange(of: model.hasLiveActivity, initial: true) { _, active in
            model.liveActivityChanged(active)
        }
        .onChange(of: model.music.nowPlaying?.trackID) { _, id in
            if id != nil { model.trackChanged(model.music.nowPlaying) }
        }
        .onChange(of: showCalendar, initial: true) { _, shows in
            model.showsCalendar = shows
        }
        .onChange(of: lightMode, initial: true) { _, isOn in
            model.isLightMode = isOn
        }
        .onChange(of: model.state) { _, state in
            if state == .open { model.calendar.selectToday() }
        }
    }

    /// Espacio entre el notch y la bolita.
    private static let bubbleGap: CGFloat = 7
    private var bubbleSize: CGFloat { model.notchSize.height - 9 }

    /// Cuántos agentes van en la bolita; `nil` si no se muestra. Solo con las alas de los agentes a la
    /// vista y varios de un mismo proveedor (con varios proveedores está el anillo).
    private var bubbleCount: Int? {
        guard model.state == .closed, model.isPeekShown, model.isPeekContentVisible, model.visibleLevel == nil,
              model.island == nil, model.agents.isActive, !model.agents.isMixedTeam else { return nil }
        let count = model.agents.activeSessions.count
        return count > 1 ? count : nil
    }

    /// Una bolita negra, suelta del notch, con cuántos agentes hay. Amarillo el número si alguno te
    /// necesita. Sale de adentro del notch y vuelve a él.
    private var agentBubble: some View {
        let count = bubbleCount
        let waits = model.agents.activeSessions.contains { $0.state == .waiting }
        return ZStack {
            if let count {
                Text("\(min(count, 99))")
                    .font(.system(size: bubbleSize * 0.5, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(waits ? Color.yellow : .white)
                    .contentTransition(.numericText(value: Double(count)))
                    .frame(width: bubbleSize, height: bubbleSize)
                    .background(Circle().fill(.black))
                    .transition(.offset(x: -(bubbleSize + Self.bubbleGap))
                        .combined(with: .scale(scale: 0.5))
                        .combined(with: .opacity))
            }
        }
        .frame(width: bubbleSize, height: bubbleSize)
        .animation(.spring(response: 0.42, dampingFraction: 0.74), value: count)
        .allowsHitTesting(false)
    }

    /// El volumen o una luz, con su barra, debajo del notch físico (sin light mode).
    private var systemHUD: some View {
        let isVisible = model.isSystemHUDShown && model.isPeekContentVisible
        return ZStack {
            if let level = model.level, level.isAdjustable {
                NotchSystemHUDView(level: level)
            }
        }
        .frame(width: model.notchSize.width + NotchGeometry.systemHUDExtraWidth,
               height: NotchGeometry.systemHUDHeight)
        // Un poco arriba del centro: abajo el cristal se curva.
        .offset(y: -3)
        .padding(.top, model.notchSize.height)
        .opacity(isVisible ? 1 : 0)
        .blur(radius: isVisible ? 0 : NotchAnimation.contentBlur)
        .allowsHitTesting(false)
    }

    /// Sin light mode: la cápsula (avisos, descarga) o la tarjeta del archivo descargado.
    private var islandContent: some View {
        let isVisible = model.state == .closed && model.isPeekContentVisible
        return ZStack(alignment: .top) {
            if let island = model.island {
                NotchIslandView(island: island, notchSize: model.notchSize,
                                chargeProgress: model.chargeProgress)
                    .id(island.key)
                    .transition(NotchAnimation.islandContent)
            }
        }
        .animation(NotchAnimation.islandMorph, value: model.island?.key)
        .opacity(isVisible ? 1 : 0)
        .blur(radius: isVisible ? 0 : NotchAnimation.contentBlur)
        .allowsHitTesting(false)
    }

    private var trackBanner: some View {
        HStack(spacing: 5) {
            Image(systemName: "music.note")
                .font(.system(size: 9, weight: .semibold))
            Text(model.trackBannerText)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
                .truncationMode(.tail)
                .contentTransition(.opacity)
        }
        .foregroundStyle(.white.opacity(0.7))
        .padding(.horizontal, 16)
        .animation(.smooth(duration: 0.25), value: model.trackBannerText)
    }

    /// Un grupo de iconos. Solo se ven si hay más de un área para elegir.
    @ViewBuilder
    private func tabBar(_ side: NotchTab.Side) -> some View {
        let tabs = model.tabs(on: side)
        if model.tabs.count > 1, !tabs.isEmpty {
            NotchTabBar(tabs: tabs, selected: model.tab, namespace: tabNamespace) { model.select($0) }
                .frame(height: model.notchSize.height)
                .opacity(model.isContentVisible ? 1 : 0)
                .blur(radius: model.isContentVisible ? 0 : NotchAnimation.contentBlur)
                .allowsHitTesting(model.isContentVisible)
                .transition(.scale(scale: 0.6).combined(with: .opacity))
        }
    }

    /// Zona de hover, en las coordenadas del cuerpo con sus orejas (el ancho incluye `radii.top`
    /// a cada lado). Cerrado: el rectángulo del notch físico, centrado arriba. Abierto: el cuerpo.
    private func hoverZone(size: CGSize, radii: (top: CGFloat, bottom: CGFloat)) -> CGRect {
        let frameWidth = size.width + 2 * radii.top
        switch model.state {
        case .closed:
            let notch = model.notchSize
            return CGRect(x: (frameWidth - notch.width) / 2, y: 0, width: notch.width, height: notch.height)
        case .open:
            return CGRect(x: radii.top, y: 0, width: size.width, height: size.height)
        }
    }

    /// Una sola área a la vez. Al cambiar, la nueva entra deslizándose desde el lado hacia donde
    /// vas y enfocándose; la vieja sale hacia el otro lado.
    private var openContent: some View {
        let slide = NotchAnimation.tabSlide * model.tabDirection
        return ZStack(alignment: .top) {
            switch model.tab {
            case .music:
                MusicPlayerView(music: model.music)
                    .transition(Self.tabTransition(slide))
            case .calendar:
                CalendarView(calendar: model.calendar, showsAllDayEvents: !hideAllDayEvents) { frame in
                    model.swipeExclusionFrames[.calendar] = frame
                }
                .frame(width: NotchGeometry.playerWidth, alignment: .top)
                .transition(Self.tabTransition(slide))
            case .shelf:
                ShelfView(shelf: model.shelf, isDropTargeted: isDropTargeted) { frame in
                    model.swipeExclusionFrames[.shelf] = frame
                }
                .frame(width: NotchGeometry.playerWidth, alignment: .top)
                .transition(Self.tabTransition(slide))
            case .agents:
                AgentsView(store: model.agents, usage: model.usage, isVisible: model.isContentVisible)
                    .frame(width: NotchGeometry.playerWidth, alignment: .top)
                    .transition(Self.tabTransition(slide))
            }
        }
    }

    private static func tabTransition(_ slide: CGFloat) -> AnyTransition {
        .asymmetric(
            insertion: .modifier(active: TabSlide(offset: slide), identity: TabSlide(offset: 0)),
            removal: .modifier(active: TabSlide(offset: -slide), identity: TabSlide(offset: 0))
        )
    }
}

/// Deslizamiento + desenfoque + opacidad para el cambio de pestaña.
private struct TabSlide: ViewModifier {
    let offset: CGFloat

    func body(content: Content) -> some View {
        content
            .offset(x: offset)
            .blur(radius: offset == 0 ? 0 : NotchAnimation.contentBlur)
            .opacity(offset == 0 ? 1 : 0)
    }
}

/// Un grupo de iconos de áreas. El elegido va en blanco sobre una cápsula que se desliza entre ellos
/// (y de un lado del notch al otro).
private struct NotchTabBar: View {
    let tabs: [NotchTab]
    let selected: NotchTab
    let namespace: Namespace.ID
    let onSelect: (NotchTab) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(tabs) { tab in
                Button { onSelect(tab) } label: {
                    Image(systemName: tab.symbol)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(tab == selected ? 1 : 0.45))
                        .frame(width: 30, height: 22)
                        .background {
                            if tab == selected {
                                Capsule()
                                    .fill(.white.opacity(0.14))
                                    .matchedGeometryEffect(id: "selected", in: namespace)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .animation(NotchAnimation.tabSwitch, value: selected)
    }
}
