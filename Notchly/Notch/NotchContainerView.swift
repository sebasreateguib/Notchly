import SwiftUI

/// Contenedor del notch: la forma negra animada y el contenido adentro.
/// Ocupa toda la ventana fija, pero solo la forma recibe el hover.
struct NotchContainerView: View {
    let model: NotchViewModel
    @AppStorage(NotchSettings.glassBottomKey) private var glassBottom = NotchSettings.glassBottomDefault
    @AppStorage(NotchSettings.showCalendarKey) private var showCalendar = NotchSettings.showCalendarDefault
    @AppStorage(NotchSettings.showGitHubKey) private var showGitHub = NotchSettings.showGitHubDefault
    @AppStorage(NotchSettings.hideAllDayEventsKey) private var hideAllDayEvents = NotchSettings.hideAllDayEventsDefault
    @AppStorage(NotchSettings.lightModeKey) private var lightMode = NotchSettings.lightModeDefault
    @AppStorage(NotchSettings.screenRecordingStyleKey) private var recordingStyle = ScreenRecordingStyle.timer.rawValue
    @AppStorage(NotchSettings.hotspotStyleKey) private var hotspotStyle = HotspotStyle.minimal.rawValue
    /// Hay algo arrastrándose sobre el notch abierto.
    @State private var isDropTargeted = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Compartido por los dos grupos de iconos: la cápsula del elegido viaja de un lado al otro,
    /// pasando por detrás del notch físico.
    @Namespace private var tabNamespace

    var body: some View {
        let size = model.bodySize
        let radii = model.radii
        let openSize = NotchGeometry.openSize(notchHeight: model.notchSize.height, tab: model.tab,
                                              agentsSize: model.agentsSize)

        VStack(spacing: 0) {
            // Franja negra fuera de la pantalla que se superpone con el borde de arriba de la forma,
            // para que nunca se vea una línea entre el notch y el borde (ver NotchGeometry.topOverflow).
            // La parte que se mete en la forma es una copia exacta de la forma, recortada a sus primeras
            // filas: así también cubre las orejas, con su misma curva y sin agregarles esquinas.
            VStack(spacing: 0) {
                Rectangle()
                    .fill(model.hidesTopOverflow ? Color.clear : Color.black)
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
                dynamicActivity(size: size, radii: radii)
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
                // Las actividades de DynamicNotch van sin filo, como allá.
                NotchShape(topCornerRadius: radii.top, bottomCornerRadius: radii.bottom)
                    .stroke(.white.opacity(0.11), lineWidth: 2)
                    .opacity(model.shownIsland == nil || model.shownIsland?.isDynamicNotch == true ? 0 : 1)
                    .allowsHitTesting(false)
            }
            .frame(width: size.width + 2 * radii.top, height: size.height)
            .clipShape(NotchShape(topCornerRadius: radii.top, bottomCornerRadius: radii.bottom))
            .shadow(color: .black.opacity(model.state == .open || model.isSystemHUDShown
                                          || (model.shownIsland != nil && model.shownIsland?.isDynamicNotch != true)
                                          ? 0.5 : 0),
                    radius: 8, y: 2)
            // DynamicNotch: una sombra amplia y suave cuando el notch cuelga bastante.
            .shadow(color: .black.opacity(model.shownIsland?.isDynamicNotch == true
                                          && size.height >= model.notchSize.height + 30 ? 0.2 : 0),
                    radius: 20)
            .overlay(alignment: .topTrailing) {
                // La bolita, a la derecha del cuerpo (las orejas de arriba no cuentan).
                agentBubble
                    .offset(x: bubbleOffset.width, y: bubbleOffset.height)
            }
            .contentShape(NotchShape(topCornerRadius: radii.top, bottomCornerRadius: radii.bottom))
            // Clic derecho en cualquier parte del notch: para llegar a los Ajustes aunque el icono de la barra
            // de menús esté oculto. Lo que tiene su propio menú (los archivos del shelf) conserva el suyo. En
            // la pantalla bloqueada no sale: cualquiera podría cerrar Notchly.
            .contextMenu {
                if !model.isOnLockScreen {
                    Button("Settings…") { SettingsWindowController.shared.show() }
                    Divider()
                    Button("Quit Notchly") { NSApp.terminate(nil) }
                }
            }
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
            // Fuera del contentShape del notch: recibe clics sin activar la apertura por hover.
            .overlay(alignment: .topLeading) {
                musicBubble
                    .offset(x: -bubbleOffset.width, y: bubbleOffset.height)
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onChange(of: model.hasLiveActivity, initial: true) { _, active in
            model.liveActivityChanged(active)
        }
        // Un agente que se pone a trabajar o te espera siempre muestra sus alas, aunque `hasLiveActivity`
        // ya estuviera en `true` por otra cosa (un aviso de agente sin ver, por ejemplo).
        .onChange(of: model.agents.isActive) { _, active in
            if active { model.peekIfNeeded() }
        }
        .onChange(of: model.music.nowPlaying?.trackID) { _, id in
            if id != nil { model.trackChanged(model.music.nowPlaying) }
        }
        .onChange(of: showCalendar, initial: true) { _, shows in
            model.showsCalendar = shows
        }
        .onChange(of: showGitHub, initial: true) { _, shows in
            model.showsGitHub = shows
        }
        .onChange(of: lightMode, initial: true) { _, isOn in
            model.isLightMode = isOn
        }
        .onChange(of: recordingStyle, initial: true) { _, style in
            model.recordingStyle = ScreenRecordingStyle(rawValue: style) ?? .timer
        }
        .onChange(of: hotspotStyle, initial: true) { _, style in
            model.hotspotStyle = HotspotStyle(rawValue: style) ?? .minimal
        }
        .onChange(of: model.state) { _, state in
            if state == .open { model.calendar.selectToday() }
        }
    }

    /// Espacio entre el notch y la bolita.
    private static let bubbleGap: CGFloat = 7
    private var bubbleSize: CGFloat { model.notchSize.height - 9 }
    private var bubbleOffset: CGSize {
        CGSize(width: bubbleSize - model.radii.top + Self.bubbleGap, height: (model.notchSize.height - bubbleSize) / 2)
    }

    private var showsBubbles: Bool {
        model.state == .closed && model.isPeekShown && model.isPeekContentVisible
            && model.visibleLevel == nil && model.island == nil
    }

    /// La carátula, fuera del notch mientras las alas son de los agentes: porque trabajan o porque alguno
    /// terminó y todavía no lo viste.
    private var musicBubble: some View {
        let agentsTakeWings = model.agents.isActive || !model.unseenFinishes.isEmpty
        let showsArtwork = showsBubbles && agentsTakeWings && model.music.nowPlaying?.isPlaying == true
        return ZStack {
            if showsArtwork {
                Button {
                    model.openMusic()
                } label: {
                    ArtworkView(image: model.music.artwork, cornerRadius: 5)
                        .frame(width: bubbleSize - 6, height: bubbleSize - 6)
                        .frame(width: bubbleSize, height: bubbleSize)
                        .background(.black, in: RoundedRectangle(cornerRadius: Self.artworkRadius, style: .continuous))
                        .overlay {
                            // Solo mientras trabajan: con un aviso sin ver, la carátula queda sin luz.
                            if model.agents.isActive {
                                bubbleLight(cornerRadius: Self.artworkRadius)
                                    .allowsHitTesting(false)
                                    .transition(.opacity)
                            }
                        }
                        .animation(.smooth(duration: 0.3), value: model.agents.isActive)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open music player")
                .transition(reduceMotion ? .opacity : .offset(x: bubbleSize + Self.bubbleGap)
                    .combined(with: .scale(scale: 0.5)).combined(with: .opacity))
            }
        }
        .frame(width: bubbleSize, height: bubbleSize)
        .animation(reduceMotion ? .smooth(duration: 0.2) : Self.bubbleAnimation, value: showsArtwork)
        .allowsHitTesting(showsArtwork)
    }

    private static let bubbleAnimation = Animation.spring(response: 0.42, dampingFraction: 0.74)
    /// Las esquinas de la islita de la carátula.
    private static let artworkRadius: CGFloat = 8

    /// El borde de una islita mientras trabajan los agentes: con light mode, la luz del notch; sin él, un
    /// anillo plano, como la Dynamic Island. En el color del agente o, con varios proveedores, en el azul
    /// de Notchly, como la luz del notch.
    @ViewBuilder
    private func bubbleLight(cornerRadius: CGFloat) -> some View {
        let agent = model.agents.activeSessions.first?.agent ?? .claude
        let mixed = model.agents.isMixedTeam
        let color = mixed ? NotchMascot.blue : agent.color
        if lightMode {
            BubbleRing(size: bubbleSize, cornerRadius: cornerRadius,
                       palette: mixed ? LightFlow.teamPalette : agent.lightPalette ?? LightFlow.tones(of: color))
        } else {
            BubbleFlatRing(size: bubbleSize, cornerRadius: cornerRadius, color: color)
        }
    }

    /// Cuántos agentes van en la bolita (contando los subagentes); `nil` si no se muestra. Solo con las
    /// alas de los agentes a la vista y varios de un mismo proveedor (con varios proveedores está el anillo).
    private var bubbleCount: Int? {
        guard showsBubbles, model.agents.isActive, !model.agents.isMixedTeam
        else { return nil }
        // Cada subagente cuenta: una sesión que lanzó 3 agentes son 3.
        let count = model.agents.activeAgentCount
        return count > 1 ? count : nil
    }

    /// Una bolita negra, suelta del notch, con cuántos agentes hay. Con el light mode prendido, la misma
    /// luz que rodea al notch, en el color del agente, la rodea; sin él, un anillo plano del mismo
    /// color. El número es blanco y se pone amarillo si alguno te necesita. Sale de adentro del notch y vuelve a él.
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
                    .overlay { bubbleLight(cornerRadius: bubbleSize / 2) }
                    .transition(.offset(x: -(bubbleSize + Self.bubbleGap))
                        .combined(with: .scale(scale: 0.5))
                        .combined(with: .opacity))
            }
        }
        .frame(width: bubbleSize, height: bubbleSize)
        .animation(Self.bubbleAnimation, value: count)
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
            if let island = model.island, !island.isDynamicNotch {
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

    /// Batería, grabación, hotspot y Face ID, como en DynamicNotch (NotchSurfaceContainerView): el
    /// contenido mide lo que mide la actividad, se estira con el notch mientras cambia de tamaño
    /// (ResizeAwareBlur), entra y sale con `notchCompact` y va recortado un poco adentro de la forma.
    private func dynamicActivity(size: CGSize, radii: (top: CGFloat, bottom: CGFloat)) -> some View {
        let notch = model.notchSize
        let full = CGSize(width: size.width + 2 * radii.top, height: size.height)
        return ZStack(alignment: .top) {
            if let island = model.shownIsland, island.isDynamicNotch {
                let target = island.dynamicNotchFrame(notch: notch).size
                DynamicActivityView(island: island)
                    .frame(width: target.width, height: target.height)
                    // Con la medida de la actividad y no la del notch: este también se ensancha al llegar el
                    // cursor, y el contenido se desenfocaba y volvía justo antes de abrirse (parpadeaba).
                    .modifier(ResizeAwareBlur(size: target))
                    .id(island.key)
                    .transition(.dynamicNotch(size: target, base: DynamicNotchMetrics.base(notch)))
            }
        }
        .frame(width: full.width, height: full.height, alignment: .top)
        .mask {
            NotchShape(topCornerRadius: max(0, radii.top - 2), bottomCornerRadius: max(0, radii.bottom - 2))
                .padding(.horizontal, 5)
                .padding(.bottom, 3)
        }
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
            let iconWidth = NotchGeometry.tabIconWidth(count: tabs.count, bodyWidth: model.openBodyWidth,
                                                       notchWidth: model.notchSize.width,
                                                       inset: NotchGeometry.tabInset(for: model.tab))
            NotchTabBar(tabs: tabs, selected: model.tab, iconWidth: iconWidth, namespace: tabNamespace) { model.select($0) }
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
                AgentsView(store: model.agents, usage: model.usage, isVisible: model.isContentVisible,
                           isTyping: model.isTyping, onTyping: model.setTyping) {
                    model.setAgentsExpanded($0)
                }
                .frame(width: model.agentsSize?.width ?? NotchGeometry.playerWidth, alignment: .top)
                .transition(Self.tabTransition(slide))
            case .github:
                GitHubView(github: .shared, isVisible: model.isContentVisible)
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
    let iconWidth: CGFloat
    let namespace: Namespace.ID
    let onSelect: (NotchTab) -> Void

    var body: some View {
        HStack(spacing: NotchGeometry.tabIconSpacing) {
            ForEach(tabs) { tab in
                Button { onSelect(tab) } label: {
                    Image(systemName: tab.symbol)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(tab == selected ? 1 : 0.45))
                        .frame(width: iconWidth, height: 22)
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

/// El borde de las islitas (la bolita de los agentes y la carátula) con el light mode prendido: la misma luz que rodea al notch
/// (EdgeGlowView), a escala. Las mismas capas de neón (`NeonLine`: luz que se derrama, resplandor
/// pálido, tubo y centro claro) y los mismos tonos del color del agente fluyendo despacio por el
/// contorno (`LightFlow`). Va pegado por fuera de lo negro, como la línea al notch, para que el
/// número quede sobre negro limpio.
private struct BubbleRing: View {
    let size: CGFloat
    /// La mitad de `size`: un círculo.
    let cornerRadius: CGFloat
    /// El primer y el último color son iguales.
    let palette: [Color]

    /// Cuánto se achica la línea del notch (su tubo mide 3,2 pt) para una bolita de ~23 pt.
    private static let scale: CGFloat = 0.5
    /// Lo que sobra alrededor para que la luz que se derrama no se corte.
    private static let margin: CGFloat = 30
    /// Igual que la luz del agente trabajando en el notch: un poco más baja que a todo su brillo.
    private static let brightness: Double = 0.78

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            let turn = (time / LightFlow.period).truncatingRemainder(dividingBy: 1)
            Canvas { graphics, canvas in
                let center = CGPoint(x: canvas.width / 2, y: canvas.height / 2)
                // 1,5 pt de aire entre el notch y su línea, también a escala.
                let ring = outline(around: center, outset: 1.5 * Self.scale)
                // El primer y el último tono son iguales: la paleta cierra el círculo sin costura.
                let flow = GraphicsContext.Shading.conicGradient(Gradient(colors: palette), center: center,
                                                                 angle: .degrees(turn * 360))
                var light = graphics
                // La luz sale solo hacia afuera: dentro de lo negro no entra, o lo tiñe de color.
                var outside = Path(CGRect(origin: .zero, size: canvas))
                outside.addPath(outline(around: center, outset: 0))
                light.clip(to: outside, style: FillStyle(eoFill: true))
                light.blendMode = .plusLighter
                for layer in NeonLine.layers {
                    var g = light
                    g.addFilter(.blur(radius: layer.blur * Self.scale))
                    let shading = layer.white ? GraphicsContext.Shading.color(.white.opacity(layer.opacity))
                                              : flow
                    g.opacity = layer.white ? 1 : layer.opacity
                    g.stroke(ring, with: shading, style: StrokeStyle(lineWidth: layer.width * Self.scale))
                }
            }
            .frame(width: size + 2 * Self.margin, height: size + 2 * Self.margin)
            .opacity(Self.brightness)
        }
        .frame(width: size, height: size)
    }

    /// El contorno de la islita, agrandado `outset` hacia cada lado.
    private func outline(around center: CGPoint, outset: CGFloat) -> Path {
        let rect = CGRect(x: center.x - size / 2, y: center.y - size / 2, width: size, height: size)
            .insetBy(dx: -outset, dy: -outset)
        guard cornerRadius < size / 2 else { return Path(ellipseIn: rect) }
        return Path(roundedRect: rect, cornerRadius: cornerRadius + outset, style: .continuous)
    }
}

/// El borde de las islitas sin light mode: una línea sólida del color del agente, sin brillo ni
/// movimiento (como los círculos de la Dynamic Island). En la bolita va separada del borde por un margen
/// negro; en la carátula, casi en el borde, para no taparla.
private struct BubbleFlatRing: View {
    let size: CGFloat
    /// La mitad de `size`: un círculo.
    let cornerRadius: CGFloat
    let color: Color

    var body: some View {
        Group {
            if cornerRadius < size / 2 {
                RoundedRectangle(cornerRadius: cornerRadius - 0.5, style: .continuous)
                    .strokeBorder(color, lineWidth: 1.5)
                    .padding(0.5)
            } else {
                Circle()
                    .strokeBorder(color, lineWidth: max(1.5, size * 0.075))
                    .padding(size * 0.09)
            }
        }
        .frame(width: size, height: size)
    }
}
