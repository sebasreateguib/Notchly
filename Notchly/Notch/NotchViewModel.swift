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
    case github

    var id: Int { rawValue }

    var symbol: String {
        switch self {
        case .music: "music.note"
        case .calendar: "calendar"
        case .shelf: "tray.full"
        case .agents: "brain"
        case .github: "square.grid.3x3.fill"
        }
    }

    enum Side { case left, right }

    var side: Side {
        switch self {
        case .music, .calendar: .left
        case .shelf, .agents, .github: .right
        }
    }
}

/// Estado del notch y la coreografía de abrir y cerrar:
/// - El contenido sale antes de que la forma se mueva y entra cuando ya casi llegó.
/// - Al cerrar con música, primero vuelve al notch desnudo y después salen las alas (`peek`).
/// Un cambio de volumen o de brillo, o el momento de conectar el cargador, para mostrar en el notch.
struct NotchLevel: Equatable {
    enum Kind { case volume, brightness, keyboard, charge, lowBattery, lowPower, capsLock, copiedText, copiedImage, pasted, shiftKey }

    let kind: Kind
    /// 0 a 1. En el Caps Lock: 1 encendido, 0 apagado.
    let value: Float
    var isMuted = false
    /// Miniatura de lo copiado o pegado, si es una imagen.
    var image: NSImage?
    /// Fue el Shift derecho (solo `.shiftKey`).
    var isRightKey = false

    /// Lo que marca la barra: con el volumen en silencio, nada.
    var fraction: Double { isMuted ? 0 : Double(value) }

    var symbol: String {
        switch kind {
        case .brightness: return "sun.max.fill"
        case .keyboard: return "light.max"
        case .charge: return "bolt.fill"
        case .lowBattery: return "battery.25percent"
        case .lowPower: return "battery.50percent"
        case .capsLock: return value > 0 ? "capslock.fill" : "capslock"
        case .copiedText: return "doc.on.doc.fill"
        case .copiedImage: return "photo.fill"
        case .pasted: return "arrow.right.doc.on.clipboard"
        case .shiftKey: return "shift.fill"
        case .volume:
            if isMuted || value < 0.01 { return "speaker.slash.fill" }
            return value < 0.34 ? "speaker.wave.1.fill" : value < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
        }
    }

    /// Avisos de la batería: se quedan más tiempo, dan un toque y rebotan el icono.
    var isBatteryAlert: Bool { kind == .charge || kind == .lowBattery || kind == .lowPower }

    /// Color del icono y del texto de las alas.
    var tint: Color {
        switch kind {
        case .lowBattery: Color(red: 1, green: 0.27, blue: 0.23)
        case .lowPower: Color(red: 1, green: 0.8, blue: 0.2)
        case .capsLock: value > 0 ? .white : .white.opacity(0.6)
        default: .white
        }
    }

    /// Los avisos que no son un nivel: en el ala derecha va una palabra en vez de un porcentaje.
    var label: String? {
        switch kind {
        case .capsLock: value > 0 ? "On" : "Off"
        case .copiedText, .copiedImage: "Copied"
        case .pasted: "Pasted"
        case .shiftKey: "Shift"
        default: nil
        }
    }

    /// Tamaño de esa palabra: «Copied» es más larga y tiene que caber en el ala.
    var labelSize: CGFloat { kind == .capsLock ? 14 : 11 }

    /// Con luz por el contorno del notch cuando el light mode está prendido.
    var hasGlow: Bool {
        switch kind {
        case .volume, .brightness, .keyboard, .charge, .lowBattery, .lowPower, .capsLock, .copiedText, .copiedImage,
             .pasted, .shiftKey:
            true
        }
    }

    /// Cuánto del contorno se enciende (0 a 1). El volumen, el brillo y la batería siguen el nivel.
    /// Caps Lock, copiado y el volumen en silencio no son un nivel: encienden el recorrido entero.
    var glowFraction: Double {
        switch kind {
        case .capsLock, .copiedText, .copiedImage, .pasted, .shiftKey: 1
        case .volume where isMuted: 1
        default: fraction
        }
    }

    /// Caps Lock y copiado: avisos de un instante, con su propia luz debajo del notch en vez de la
    /// línea que recorre el borde de la pantalla.
    var isNotice: Bool {
        switch kind {
        case .capsLock, .copiedText, .copiedImage, .pasted, .shiftKey: true
        default: false
        }
    }

    /// Usa la luz corta debajo del notch: los avisos y el volumen en silencio.
    var usesNoticeGlow: Bool { isNotice || (kind == .volume && isMuted) }

    /// Lo que se sube y se baja con teclas: sin light mode, se muestra bajo el notch como en macOS.
    var isAdjustable: Bool { kind == .volume || kind == .brightness || kind == .keyboard }

    /// El icono salta al aparecer.
    var bouncesOnAppear: Bool {
        switch kind {
        case .charge, .lowBattery, .lowPower, .capsLock, .copiedText, .copiedImage, .pasted, .shiftKey: true
        case .volume, .brightness, .keyboard: false
        }
    }

    var percent: String { isMuted ? "Off" : "\(Int((value * 100).rounded()))%" }
}

/// Un agente que terminó (o falló) con el notch cerrado y que todavía no viste.
struct AgentFinishNotice: Equatable {
    let sessionID: String
    let agent: AgentKind
    let failed: Bool
}

@MainActor
@Observable
final class NotchViewModel {
    let music: MusicService
    let calendar: CalendarService
    let shelf: ShelfStore
    let agents: AgentSessionStore
    /// El uso de cada proveedor de IA (panel del área de agentes).
    let usage = ProviderUsageService()

    var notchSize = CGSize(width: 185, height: 32)
    /// Hay otra pantalla pegada arriba de la del notch: la franja que sobresale caería encima de ella,
    /// así que se deja transparente (ver NotchGeometry.topOverflow).
    var hidesTopOverflow = false
    /// Pestaña de calendario (preferencia del menú).
    var showsCalendar = NotchSettings.showCalendarDefault {
        didSet { if !showsCalendar, tab == .calendar { tab = .music } }
    }
    /// Área de GitHub (Ajustes → GitHub).
    var showsGitHub = NotchSettings.showGitHubDefault {
        didSet { if !showsGitHub, tab == .github { tab = .music } }
    }
    /// Área que se ve con el notch abierto.
    private(set) var tab: NotchTab = .music
    /// La última área que elegiste tú (con los iconos o deslizando). Los avisos y las actividades en
    /// vivo cambian `tab` sin tocar esta.
    private var chosenTab: NotchTab = .music
    /// Hacia dónde fue el último cambio (1: a la derecha, -1: a la izquierda), para la transición.
    private(set) var tabDirection: CGFloat = 1
    /// Zona de cada área donde el deslizamiento lateral es de la vista y no cambia de pestaña (todo el
    /// calendario, la fila del shelf cuando tiene scroll), en coordenadas de la ventana con el origen
    /// arriba a la izquierda. Una por área: así la que se va no le borra la zona a la que entra.
    var swipeExclusionFrames: [NotchTab: CGRect] = [:]
    var swipeExclusionFrame: CGRect { swipeExclusionFrames[tab] ?? .null }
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
            guard let self else { return }
            // Primero la explosión; el notch se abre un momento después, ya con la onda en marcha.
            let rippled = self.rippleIfNeeded(for: alert)
            self.presentAlert(alert, openAfter: rippled ? NotchAnimation.alertOpenAfterRipple : nil)
        }
        agents.onAlertResolved = { [weak self] _ in self?.alertResolved() }
        agents.onAlertDismissed = { [weak self] in self?.scheduleAlertClose(after: .milliseconds(300), force: true) }
    }

    /// Hay algo en vivo para las alas del notch cerrado: música o un agente trabajando.
    var hasLiveActivity: Bool {
        !isGreeting && (music.showsLiveActivity || agents.isActive || level != nil || !unseenFinishes.isEmpty
            || hasDownloadActivity || usageCard != nil || hasSystemActivity)
    }

    // MARK: - Sin light mode: la cápsula y la tarjeta (NotchIslandView)

    /// LARP mode (se llamó «light mode» y «Build mode»; el nombre interno y la clave de Ajustes se
    /// quedaron). La vista lo mantiene al día con Ajustes.
    var isLightMode = NotchSettings.lightMode
    /// La descarga en curso.
    private(set) var download: DownloadActivity?
    /// La tarjeta del archivo que acaba de bajar.
    private(set) var downloadCard: FinishedDownload?
    /// La tarjeta del límite de uso de un agente.
    private(set) var usageCard: UsageLimitNotice?
    /// La última tarjeta del límite y cuándo salió: su luz (LARP mode) se apaga sola con el tiempo,
    /// y no se borra al irse la tarjeta para que no se corte de golpe mientras se recoge.
    private(set) var usageGlow: UsageLimitNotice?
    private(set) var usageGlowStart = Date.distantPast
    private var usageCardTask: Task<Void, Never>?
    /// El «hello» del primer arranque va solo: desde que abre la app hasta que se recoge, el notch está en
    /// silencio (sin alas de música o agentes, sin luces ni avisos) y lo demás entra después.
    private(set) var isGreeting = NotchSettings.welcomeDue
    /// La tarjeta de «hello» al abrir la app.
    private(set) var showsWelcome = false
    /// Cuándo empezó la bienvenida: su luz arranca de nuevo con cada una.
    private(set) var welcomeStart = Date()
    private var cardTask: Task<Void, Never>?

    /// Lo que va en la cápsula o en la tarjeta, por orden de importancia. Con light mode, nada: ahí
    /// van las alas y la luz. El volumen, el brillo y la luz del teclado tampoco: tienen su barra.
    var island: NotchIsland? {
        // Face ID va primero: en la pantalla bloqueada no hay nada más que mirar.
        if let faceID, faceID.isShown { return .faceID(faceID) }
        // La bienvenida sale en los dos modos.
        if showsWelcome { return .welcome }
        // El dictado gana a los avisos: mientras el micrófono está prendido, tiene que verse.
        if let dictation { return .dictation(dictation) }
        // Batería baja o llena (DynamicNotch): solo sin LARP mode, que ya avisa con sus alas y su luz.
        if let batteryNotice, !isLightMode { return .battery(batteryNotice) }
        // Los audífonos que se conectan salen en los dos modos: es un aviso corto, como la batería.
        if let headphonesNotice { return .headphones(headphonesNotice) }
        // El límite de uso también sale en los dos modos: es para leerlo, no un destello.
        if let usageCard { return .usageLimit(usageCard) }
        guard !isLightMode else { return nil }
        if let level = visibleLevel { return level.isAdjustable ? nil : .level(level) }
        if let downloadCard { return .downloaded(downloadCard) }
        if let download { return .downloading(download) }
        // La grabación y el hotspot, como en DynamicNotch, solo sin LARP mode. La grabación gana a la
        // música y a los agentes; el hotspot, que puede durar horas, solo sale si no hay nada más.
        guard !isGreeting else { return nil }
        if let recordingSince { return .recording(since: recordingSince, style: recordingStyle) }
        if let hotspot, !agents.isActive, unseenFinishes.isEmpty, !music.showsLiveActivity {
            return .hotspot(style: hotspotStyle, battery: hotspot.battery)
        }
        return nil
    }

    /// La cápsula o la tarjeta que se ve ahora (con el notch cerrado y ya crecido).
    var shownIsland: NotchIsland? { state == .closed && isPeekShown ? island : nil }

    private var hasDownloadActivity: Bool { !isLightMode && (download != nil || downloadCard != nil) }

    /// Hay algo que mantiene las alas afuera cuando se va un aviso. Incluye los agentes que terminaron y
    /// siguen sin verse: si no, al irse un aviso de copiar o pegar las alas se recogían con el ✓ y, como
    /// `hasLiveActivity` seguía en `true`, no volvían a salir cuando el agente retomaba el trabajo.
    private var keepsPeek: Bool {
        music.showsLiveActivity || agents.isActive || hasDownloadActivity || usageCard != nil || !unseenFinishes.isEmpty
            || hasSystemActivity || (batteryNotice != nil && !isLightMode) || headphonesNotice != nil
    }

    func downloadChanged(_ activity: DownloadActivity?) {
        let appears = download == nil && activity != nil
        let leaves = download != nil && activity == nil
        guard appears || leaves else {
            withAnimation(.smooth(duration: 0.25)) { download = activity }
            return
        }
        shapeAnimation = NotchAnimation.islandMorph
        withAnimation(appears ? NotchAnimation.islandMorph : NotchAnimation.islandCollapse) {
            download = activity
            if appears, !isLightMode { cancelTrackBanner() }
            // Era lo único en las alas: se recoge todo junto, sin pasar por las alas vacías.
            if leaves, state == .closed, !hasLiveActivity {
                isPeekContentVisible = false
                isPeekShown = false
            }
        }
    }

    /// Terminó una descarga: la cápsula crece en la tarjeta del archivo por un momento.
    func downloadFinished(_ file: FinishedDownload) {
        guard !isLightMode, state == .closed, !isFileDragActive else { return }
        cardTask?.cancel()
        shapeAnimation = NotchAnimation.islandMorph
        withAnimation(NotchAnimation.islandMorph) {
            downloadCard = file
            cancelTrackBanner()
        }
        if !isPeekShown || !isPeekContentVisible {
            peekTask?.cancel()
            showPeek()
        }
        cardTask = Task { [weak self] in
            try? await Task.sleep(for: NotchAnimation.downloadCardHold)
            guard !Task.isCancelled else { return }
            await self?.hideDownloadCard()
        }
    }

    /// Al abrir la app: el notch crece en una tarjeta donde se escribe «hello», y se recoge.
    func showWelcome() {
        guard state == .closed, !isFileDragActive, !showsWelcome else {
            isGreeting = false
            return
        }
        cardTask?.cancel()
        welcomeStart = Date()
        shapeAnimation = NotchAnimation.islandMorph
        withAnimation(NotchAnimation.islandMorph) {
            showsWelcome = true
            cancelTrackBanner()
        }
        if !isPeekShown || !isPeekContentVisible {
            peekTask?.cancel()
            showPeek()
        }
        cardTask = Task { [weak self] in
            try? await Task.sleep(for: NotchAnimation.welcomeHold)
            guard !Task.isCancelled else { return }
            await self?.hideWelcome()
        }
    }

    private func hideWelcome() async {
        // Se recoge entera aunque haya música o agentes: lo demás entra después, no se mezcla con el «hello».
        let collapses = state == .closed && level == nil && download == nil && downloadCard == nil && usageCard == nil
            && batteryNotice == nil
        shapeAnimation = NotchAnimation.islandCollapse
        if collapses {
            withAnimation(NotchAnimation.levelContentOut) { isPeekContentVisible = false }
            withAnimation(NotchAnimation.islandCollapse) { isPeekShown = false }
            try? await Task.sleep(for: NotchAnimation.levelClearDelay)
            guard !Task.isCancelled else { return }
            showsWelcome = false
        } else {
            withAnimation(NotchAnimation.islandCollapse) { showsWelcome = false }
        }
        isGreeting = false
        // Ahora sí: las alas de lo que está en curso.
        if state == .closed, hasLiveActivity { showPeek() }
    }

    private func hideDownloadCard() async {
        let collapses = state == .closed && level == nil && download == nil && usageCard == nil
            && !music.showsLiveActivity && !agents.isActive && unseenFinishes.isEmpty
            && !hasSystemActivity && batteryNotice == nil
        shapeAnimation = NotchAnimation.islandCollapse
        if collapses {
            // Primero se apaga el contenido y la forma se recoge con él puesto.
            withAnimation(NotchAnimation.levelContentOut) { isPeekContentVisible = false }
            withAnimation(NotchAnimation.islandCollapse) { isPeekShown = false }
            try? await Task.sleep(for: NotchAnimation.levelClearDelay)
            guard !Task.isCancelled else { return }
            downloadCard = nil
        } else {
            withAnimation(NotchAnimation.islandCollapse) { downloadCard = nil }
        }
    }

    /// El límite de la sesión de un agente pasó el 80 %, el 90 % o se acabó: el notch crece en una
    /// tarjeta que dice cuánto queda y cuándo se reinicia. Devuelve si se mostró: con el notch abierto
    /// (o arrastrando un archivo) no, y UsageLimitMonitor lo vuelve a intentar en la próxima lectura.
    @discardableResult
    func showUsageLimit(_ notice: UsageLimitNotice) -> Bool {
        guard NotchSettings.usageLimitAlertsEnabled else { return true }
        // Durante el «hello» no: UsageLimitMonitor lo vuelve a intentar en la próxima lectura.
        guard state == .closed, !isFileDragActive, !isGreeting else { return false }
        if NotchSettings.haptics {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        }
        usageCardTask?.cancel()
        shapeAnimation = NotchAnimation.islandMorph
        usageGlow = notice
        usageGlowStart = Date()
        withAnimation(NotchAnimation.islandMorph) {
            usageCard = notice
            cancelTrackBanner()
        }
        if !isPeekShown || !isPeekContentVisible {
            peekTask?.cancel()
            showPeek()
        }
        usageCardTask = Task { [weak self] in
            try? await Task.sleep(for: NotchAnimation.usageCardHold)
            guard !Task.isCancelled else { return }
            await self?.hideUsageCard()
        }
        return true
    }

    private func hideUsageCard() async {
        let collapses = state == .closed && level == nil && download == nil && downloadCard == nil
            && !showsWelcome && !music.showsLiveActivity && !agents.isActive && unseenFinishes.isEmpty
            && !hasSystemActivity && batteryNotice == nil
        shapeAnimation = NotchAnimation.islandCollapse
        if collapses {
            withAnimation(NotchAnimation.levelContentOut) { isPeekContentVisible = false }
            withAnimation(NotchAnimation.islandCollapse) { isPeekShown = false }
            try? await Task.sleep(for: NotchAnimation.levelClearDelay)
            guard !Task.isCancelled else { return }
            usageCard = nil
        } else {
            withAnimation(NotchAnimation.islandCollapse) { usageCard = nil }
        }
    }

    // MARK: - Batería baja o llena, grabación, hotspot y Face ID

    /// El aviso de batería baja o llena, como tarjeta o cápsula (BatteryNoticeView).
    private(set) var batteryNotice: BatteryNotice?
    private var batteryTask: Task<Void, Never>?
    /// Desde cuándo algo graba la pantalla (ScreenRecordingMonitor); `nil` sin grabación.
    private(set) var recordingSince: Date?
    /// Conectada al hotspot de un iPhone (HotspotMonitor).
    private(set) var hotspot: HotspotActivity?
    /// Face ID en la pantalla bloqueada (FaceIDController).
    private(set) var faceID: FaceIDPresentation?
    /// La ventana del notch está sobre la pantalla bloqueada (lo pone NotchWindowController).
    var isOnLockScreen = false
    /// Los estilos de Ajustes; NotchContainerView los mantiene al día.
    var recordingStyle = NotchSettings.screenRecordingStyle
    var hotspotStyle = NotchSettings.hotspotStyle

    /// La grabación, el hotspot, Face ID o el dictado: mantienen el notch con alas (o con su tarjeta).
    private var hasSystemActivity: Bool {
        (!isLightMode && (recordingSince != nil || hotspot != nil)) || faceID?.isShown == true || dictation != nil
    }

    func showBatteryNotice(_ notice: BatteryNotice) {
        guard state == .closed, !isFileDragActive, !isGreeting else { return }
        if NotchSettings.haptics {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        }
        // Como DynamicNotch: el sonido entra cuando el notch ya va creciendo.
        if notice.kind == .low, NotchSettings.lowBatterySound, !SoundSilence.isSilenced {
            Task {
                try? await Task.sleep(for: .milliseconds(400))
                NSSound(named: "Funk")?.play()
            }
        }
        batteryTask?.cancel()
        presentActivity { batteryNotice = notice }
        batteryTask = Task { [weak self] in
            try? await Task.sleep(for: DynamicNotchMetrics.batteryHold)
            guard !Task.isCancelled else { return }
            self?.dismissActivity { self?.batteryNotice = nil }
        }
    }

    /// Se conectaron unos audífonos (HeadphonesMonitor): salen unos segundos y se van.
    private(set) var headphonesNotice: HeadphonesNotice?
    private var headphonesTask: Task<Void, Never>?

    func showHeadphones(_ device: HeadphonesActivity) {
        guard state == .closed, !isFileDragActive, !isGreeting else { return }
        let notice = HeadphonesNotice(device: device, style: NotchSettings.headphonesStyle,
                                      batteryStyle: NotchSettings.headphonesBatteryStyle)
        headphonesTask?.cancel()
        presentActivity { headphonesNotice = notice }
        headphonesTask = Task { [weak self] in
            try? await Task.sleep(for: DynamicNotchMetrics.headphonesHold)
            guard !Task.isCancelled else { return }
            self?.dismissActivity { self?.headphonesNotice = nil }
        }
    }

    /// Estás dictando (DictationService).
    private(set) var dictation: DictationPhase?

    func dictationChanged(_ phase: DictationPhase?) {
        if phase != nil, dictation == nil {
            presentActivity { dictation = phase }
        } else if phase == nil {
            dismissActivity { dictation = nil }
        } else {
            withAnimation(DynamicNotchMetrics.update) { dictation = phase }
        }
    }

    func recordingChanged(_ since: Date?) {
        if isLightMode {
            recordingSince = since  // con LARP mode no se muestra; queda por si lo apagas
        } else if since != nil {
            presentActivity { recordingSince = since }
        } else {
            dismissActivity { recordingSince = nil }
        }
    }

    func hotspotChanged(_ activity: HotspotActivity?) {
        if isLightMode || (hotspot != nil && activity != nil) {
            // Con LARP mode no se muestra; o solo cambió la batería del iPhone.
            hotspot = activity
        } else if activity != nil {
            presentActivity { hotspot = activity }
        } else {
            dismissActivity { hotspot = nil }
        }
    }

    /// Face ID cambió de fase (o se fue, con `nil`).
    func faceIDChanged(_ presentation: FaceIDPresentation?) {
        let wasShown = faceID?.isShown == true
        let isShown = presentation?.isShown == true
        if isShown, !wasShown {
            presentActivity { faceID = presentation }
        } else if !isShown, wasShown {
            dismissActivity { faceID = presentation }
        } else {
            // Mismo estilo, otra fase: el candado crece al escanear (DynamicNotch: `updateContent`).
            shapeAnimation = DynamicNotchMetrics.update
            withAnimation(DynamicNotchMetrics.update) { faceID = presentation }
        }
    }

    /// Una actividad de DynamicNotch aparece: el notch crece con su spring y el contenido entra con él.
    private func presentActivity(_ change: () -> Void) {
        shapeAnimation = DynamicNotchMetrics.show
        withAnimation(DynamicNotchMetrics.show) {
            change()
            guard state == .closed else { return }
            cancelTrackBanner()
            isPeekShown = true
            isPeekContentVisible = true
        }
        if state == .closed { peekTask?.cancel() }
    }

    /// Se va: el notch se recoge con su spring (o pasa a lo que quede, como la música o un agente) y el
    /// contenido sale con él.
    private func dismissActivity(_ change: () -> Void) {
        shapeAnimation = DynamicNotchMetrics.hide
        withAnimation(DynamicNotchMetrics.hide) {
            change()
            guard state == .closed else { return }
            let keeps = keepsPeek || level != nil || showsWelcome || download != nil || downloadCard != nil
                || faceID?.isShown == true
            if !keeps { isPeekShown = false }
        }
    }

    // MARK: - Volumen, brillo y carga

    /// Ancho de cada ala: más anchas mientras se muestra el volumen, el brillo o la carga.
    var wingWidth: CGFloat {
        // Los avisos de agentes sin ver también ensanchan las alas: la campana y el número no caben
        // en un ala normal.
        let wide = isLevelShown || (!agents.isActive && !unseenFinishes.isEmpty)
        let base = wide ? NotchGeometry.levelWingWidth : NotchGeometry.peekWingWidth
        // Con la fila de la canción, el cuerpo es un poco más ancho; las alas absorben ese ancho extra
        // para que lo de cada ala quede en el mismo lugar respecto al borde.
        return base + (isTrackBannerShown ? NotchGeometry.trackBannerExtraWidth / 2 : 0)
    }

    // MARK: - Canción nueva

    /// Tamaño del contorno de luz del volumen, el brillo y la carga: el cuerpo con sus alas, sin el
    /// hover, y con la fila de la canción cuando está a la vista.
    var levelGlowSize: CGSize {
        let banner = isPeekShown && isTrackBannerShown ? NotchGeometry.trackBannerHeight : 0
        return CGSize(width: bodySize.width, height: notchSize.height + banner)
    }

    /// El movimiento con el que cambió la forma por última vez, para que la luz la siga igual.
    private(set) var shapeAnimation = NotchAnimation.levelResize

    /// El notch cerrado está crecido hacia abajo, con la fila «♪ Título — Artista».
    private(set) var isTrackBannerShown = false
    /// El texto de esa fila está a la vista (entra un instante después de que la forma crece).
    private(set) var isTrackBannerTextVisible = false
    private(set) var trackBannerText = ""
    private var trackBannerTask: Task<Void, Never>?
    /// Cuándo cambió la canción por última vez: arranca la luz del contorno (LARP mode).
    private(set) var trackLightStart = Date.distantPast

    /// Lo llama la vista cuando cambia la canción (al retroceder, avanzar o empezar una nueva).
    func trackChanged(_ nowPlaying: NowPlaying?) {
        guard NotchSettings.trackBannerEnabled, let nowPlaying, !isGreeting,
              state == .closed, music.showsLiveActivity, island == nil
        else { return }

        let text = nowPlaying.artist.map { "\(nowPlaying.title) — \($0)" } ?? nowPlaying.title
        trackLightStart = Date()
        let wasShown = isTrackBannerShown
        trackBannerTask?.cancel()
        trackBannerText = text

        trackBannerTask = Task { [weak self] in
            guard let self else { return }
            if !wasShown {
                self.shapeAnimation = NotchAnimation.trackBannerIn
                withAnimation(NotchAnimation.trackBannerIn) { self.isTrackBannerShown = true }
                try? await Task.sleep(for: NotchAnimation.trackBannerTextInDelay)
                guard !Task.isCancelled else { return }
            }
            withAnimation(NotchAnimation.trackBannerTextIn) { self.isTrackBannerTextVisible = true }
            try? await Task.sleep(for: NotchAnimation.trackBannerHold)
            guard !Task.isCancelled else { return }
            await self.hideTrackBanner()
        }
    }

    #if DEBUG
    /// Solo en Debug (tools/simulate.sh): dispara el aviso con otra canción, como al saltar de pista.
    func simulateTrackChange() {
        var fake = music.nowPlaying ?? NowPlaying(
            title: "Babydoll", artist: "Dominic Fike", album: nil, bundleIdentifier: "com.apple.Music",
            isPlaying: true, duration: 200, elapsed: 0, timestamp: .now, playbackRate: 1)
        fake.title = "Babydoll"
        fake.artist = "Dominic Fike"
        trackChanged(fake)
    }
    #endif

    /// Primero se va el texto y después se recoge la forma.
    private func hideTrackBanner() async {
        withAnimation(NotchAnimation.trackBannerTextOut) { isTrackBannerTextVisible = false }
        try? await Task.sleep(for: .milliseconds(120))
        guard !Task.isCancelled else { return }
        shapeAnimation = NotchAnimation.trackBannerOut
        withAnimation(NotchAnimation.trackBannerOut) { isTrackBannerShown = false }
    }

    /// Apaga el aviso de golpe, dentro de la animación que ya esté en marcha (abrir, volumen, etc.).
    private func cancelTrackBanner() {
        trackBannerTask?.cancel()
        isTrackBannerTextVisible = false
        isTrackBannerShown = false
    }

    /// El volumen, el brillo, la carga o un aviso (Caps Lock, copiado) que acabas de mostrar: se ve en
    /// las alas y, con el light mode, con una barra de luz por el contorno del notch (NotchEffectsView).
    private(set) var level: NotchLevel?
    /// Hasta dónde llega la luz de la carga (0 a 1). Se vacía y se vuelve a llenar cada vez que
    /// conectas el cargador.
    private(set) var chargeProgress: Double = 0

    /// El progreso que dibuja la luz de este aviso. La carga no usa la fracción del nivel: se llena
    /// con la suya.
    func glowFraction(for level: NotchLevel) -> Double {
        level.kind == .charge ? chargeProgress : level.glowFraction
    }
    /// Cuándo llegó el último aviso de Caps Lock o de copiado: su luz se vuelve a encender cada vez,
    /// aunque llegue el mismo aviso dos veces seguidas.
    private(set) var noticeStart = Date()
    /// Si `level` está a la vista. Al irse, primero se apaga esto y `level` sigue hasta que la forma
    /// termina de recogerse: así la luz se achica junto con el notch en vez de quedar como un fantasma.
    private(set) var isLevelShown = false
    private var levelTask: Task<Void, Never>?
    /// El último aviso va bajo el notch, con la barra de macOS (volumen y luces sin light mode).
    private var usesSystemHUD = false
    /// El fondo es el de esa barra. Sigue así mientras se recoge, para que el degradado no salte, y
    /// vuelve al del notch abierto al abrirlo.
    private(set) var isCompactBackground = false

    /// El notch está crecido hacia abajo con esa barra (NotchSystemHUDView).
    var isSystemHUDShown: Bool { state == .closed && isPeekShown && isLevelShown && usesSystemHUD }

    /// Lo que muestran las alas (y la luz) en este momento.
    var visibleLevel: NotchLevel? { isLevelShown ? level : nil }

    /// El aviso que escriben las alas. El de la barra bajo el notch no pasa por ellas: ni al llegar ni
    /// al irse se ve su icono o su porcentaje arriba.
    var wingLevel: NotchLevel? { usesSystemHUD ? nil : visibleLevel }

    /// Con light mode, Caps Lock, copiar, pegar, Shift y silencio se muestran con NoticeWings.
    var isNoticeShown: Bool { isLightMode && state == .closed && isLevelShown && level?.usesNoticeGlow == true }

    /// Hasta cuándo se ignoran los cambios de brillo: al conectar el cargador, macOS lo ajusta solo y
    /// ese aviso taparía el de la carga.
    private var brightnessQuietUntil = Date.distantPast

    /// `fromKeys`: lo pediste con una tecla, así que se muestra aunque sea justo al cargar.
    func showLevel(_ newLevel: NotchLevel, fromKeys: Bool = false) {
        guard NotchSettings.levelHUDEnabled else { return }
        // La luz del teclado solo tiene barra, no luz por el contorno.
        if newLevel.kind == .keyboard, NotchSettings.lightMode { return }
        if newLevel.kind == .brightness, !fromKeys, Date() < brightnessQuietUntil { return }
        present(newLevel, hold: .seconds(1.5))
    }

    /// Conectaste el cargador: las alas muestran el rayo y el porcentaje, y la luz se llena hasta la carga.
    func showCharge(_ fraction: Float) {
        guard NotchSettings.chargeHUDEnabled else { return }
        brightnessQuietUntil = Date().addingTimeInterval(NotchAnimation.chargeBrightnessQuiet)
        present(NotchLevel(kind: .charge, value: min(1, max(0, fraction))), hold: NotchAnimation.chargeHold)
    }

    /// Activaste o desactivaste el Caps Lock: las alas muestran el icono y «On» u «Off».
    func showCapsLock(_ isOn: Bool) {
        guard NotchSettings.capsLockHUDEnabled else { return }
        present(NotchLevel(kind: .capsLock, value: isOn ? 1 : 0), hold: NotchAnimation.noticeHold)
    }

    /// Copiaste un texto o una imagen: las alas muestran el icono (o la miniatura) y «Copied».
    func showCopied(_ copied: CopiedContent) {
        guard NotchSettings.copyHUDEnabled else { return }
        switch copied {
        case .text:
            present(NotchLevel(kind: .copiedText, value: 1), hold: NotchAnimation.noticeHold)
        case .image(let thumbnail):
            present(NotchLevel(kind: .copiedImage, value: 1, image: thumbnail), hold: NotchAnimation.noticeHold)
        }
    }

    /// Pegaste (⌘V): el icono y «Pasted».
    func showPasted(_ pasted: CopiedContent) {
        guard NotchSettings.pasteHUDEnabled else { return }
        var notice = NotchLevel(kind: .pasted, value: 1)
        if case .image(let thumbnail) = pasted { notice.image = thumbnail }
        present(notice, hold: NotchAnimation.noticeHold)
    }

    /// Tocaste Shift solo.
    func showShift(isRight: Bool) {
        guard NotchSettings.shiftHUDEnabled else { return }
        present(NotchLevel(kind: .shiftKey, value: 1, isRightKey: isRight), hold: NotchAnimation.noticeHold)
    }

    /// La carga bajó del umbral o se activó el modo de bajo consumo. La batería baja sale como la
    /// tarjeta o la cápsula de BatteryNoticeView; el modo de bajo consumo, en las alas.
    func showBatteryAlert(_ kind: NotchLevel.Kind, _ fraction: Float) {
        guard NotchSettings.batteryAlertsEnabled, kind == .lowBattery || kind == .lowPower else { return }
        // Con LARP mode, la batería baja sale en las alas con su luz, como siempre.
        if kind == .lowBattery, !isLightMode {
            showBatteryNotice(BatteryNotice(kind: .low, fraction: fraction, style: NotchSettings.lowBatteryStyle))
            return
        }
        present(NotchLevel(kind: kind, value: min(1, max(0, fraction))), hold: NotchAnimation.batteryAlertHold)
    }

    /// Terminó de cargar.
    func showFullBattery(_ fraction: Float) {
        // Solo sin LARP mode: con él ya está el aviso de carga.
        guard NotchSettings.fullBatteryAlert, !isLightMode else { return }
        showBatteryNotice(BatteryNotice(kind: .full, fraction: fraction, style: NotchSettings.fullBatteryStyle))
    }

    private func present(_ newLevel: NotchLevel, hold: Duration) {
        guard state == .closed, !isFileDragActive, !isGreeting else { return }
        // La línea de luz solo se mueve con el volumen y el brillo: un clic por cada paso.
        if newLevel.kind == .volume || newLevel.kind == .brightness {
            let moved = level?.kind != newLevel.kind || abs((level?.fraction ?? -1) - newLevel.fraction) > 0.001
            if moved, NotchSettings.levelClick, SoundSilence.allowsLevelClick(brightness: newLevel.kind == .brightness) {
                LevelClickPlayer.play(fraction: newLevel.fraction)
            }
        }
        if newLevel.isBatteryAlert, NotchSettings.haptics {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        }
        if newLevel.kind == .charge {
            // La luz nace vacía y, un instante después (cuando ya se pintó vacía), se llena hasta la carga.
            var reset = Transaction()
            reset.disablesAnimations = true
            withTransaction(reset) { chargeProgress = 0 }
            let target = Double(newLevel.value)
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(80))
                guard let self, self.level?.kind == .charge else { return }
                withAnimation(NotchAnimation.chargeFill) { self.chargeProgress = target }
            }
        }
        // Volver a tocar el volumen ya en silencio no repite la luz del silencio.
        let wasMuted = level?.kind == .volume && level?.isMuted == true
        if newLevel.isNotice || (newLevel.usesNoticeGlow && !wasMuted) { noticeStart = Date() }
        let dropsDown = newLevel.isAdjustable && !isLightMode
        let resize = isLightMode || dropsDown ? NotchAnimation.levelResize : NotchAnimation.islandMorph
        shapeAnimation = resize
        withAnimation(resize) {
            level = newLevel
            isLevelShown = true
            usesSystemHUD = dropsDown
            isCompactBackground = dropsDown
            // La cápsula no lleva la fila de la canción.
            if !isLightMode { cancelTrackBanner() }
        }
        levelTask?.cancel()
        // Volviste a tocar el volumen (o conectaste el cargador) mientras se recogía: las alas vuelven a salir.
        if !isPeekShown || !isPeekContentVisible {
            peekTask?.cancel()
            showPeek()
        }
        levelTask = Task { [weak self] in
            try? await Task.sleep(for: hold)
            guard !Task.isCancelled else { return }
            await self?.hideLevel()
        }
    }

    private func hideLevel() async {
        // Con música o un agente, las alas se quedan y vuelven a su ancho normal. Sin nada más en
        // vivo, la forma se recoge de una sola vez hasta el notch físico, con el icono y el
        // porcentaje todavía puestos mientras se desvanecen.
        let collapses = state == .closed && !keepsPeek
        let resize = isLightMode || usesSystemHUD ? NotchAnimation.levelResize : NotchAnimation.islandCollapse
        if collapses {
            withAnimation(NotchAnimation.levelContentOut) { isPeekContentVisible = false }
        }
        shapeAnimation = resize
        withAnimation(resize) {
            if collapses { isPeekShown = false } else { isLevelShown = false }
        }
        try? await Task.sleep(for: NotchAnimation.levelClearDelay)
        guard !Task.isCancelled else { return }
        isLevelShown = false
        level = nil
    }

    /// Tamaño del cuerpo (sin contar las orejas de arriba).
    var bodySize: CGSize {
        switch state {
        case .open:
            return NotchGeometry.openSize(notchHeight: notchSize.height, tab: tab, agentsSize: agentsSize)
        case .closed:
            if isSystemHUDShown {
                return CGSize(width: notchSize.width + NotchGeometry.systemHUDExtraWidth,
                              height: notchSize.height + NotchGeometry.systemHUDHeight)
            }
            let growth = isHovering ? NotchGeometry.hoverGrowth : .zero
            if let island = shownIsland {
                let size = island.size(notch: notchSize)
                return CGSize(width: size.width + growth.width, height: size.height + growth.height)
            }
            let wings = isPeekShown ? 2 * wingWidth : 0
            let banner = isPeekShown && isTrackBannerShown ? NotchGeometry.trackBannerHeight : 0
            return CGSize(width: notchSize.width + wings + growth.width,
                          height: notchSize.height + growth.height + banner)
        }
    }

    /// El ancho del cuerpo abierto en el área de ahora, aunque el notch esté cerrado.
    var openBodyWidth: CGFloat {
        NotchGeometry.openSize(notchHeight: notchSize.height, tab: tab, agentsSize: agentsSize).width
    }

    var radii: (top: CGFloat, bottom: CGFloat) {
        if state == .open {
            return tab == .music || tab == .calendar ? NotchGeometry.roundRadii : NotchGeometry.openRadii
        }
        if isSystemHUDShown { return NotchGeometry.systemHUDRadii }
        guard let island = shownIsland else { return NotchGeometry.closedRadii }
        if island.isDynamicNotch { return island.dynamicNotchFrame(notch: notchSize).radii }
        return island.isCard ? NotchGeometry.islandCardRadii : NotchGeometry.islandCompactRadii
    }

    // MARK: - Pestañas

    /// Áreas con icono. El shelf está siempre, aunque esté vacío (para ir a soltar algo).
    /// Los agentes también están siempre: sin sesiones muestran lo que te queda de cada proveedor.
    var tabs: [NotchTab] {
        NotchTab.allCases.filter { tab in
            switch tab {
            case .music, .shelf, .agents: true
            case .calendar: showsCalendar
            case .github: showsGitHub
            }
        }
    }

    func tabs(on side: NotchTab.Side) -> [NotchTab] {
        tabs.filter { $0.side == side }
    }

    /// El área de agentes muestra el detalle de un proveedor o una pregunta: el notch abierto crece
    /// a este tamaño de contenido para que quepa. `nil`: el tamaño de siempre. La vista de agentes lo
    /// pone y lo quita; al cambiar de área o cerrar, se quita solo.
    private(set) var agentsExpandedSize: CGSize?

    /// El tamaño del contenido de agentes, si está en esa área y creció.
    var agentsSize: CGSize? { tab == .agents ? agentsExpandedSize : nil }

    func setAgentsExpanded(_ size: CGSize?) {
        // Nunca tan angosto que los iconos de las áreas choquen con el notch físico.
        let size = size.map { CGSize(width: max($0.width, minimumOpenContentWidth), height: $0.height) }
        guard agentsExpandedSize != size else { return }
        withAnimation(NotchAnimation.tabSwitch) { agentsExpandedSize = size }
    }

    /// El contenido más angosto que deja lugar, a cada lado del notch físico, a los iconos de las
    /// áreas (30 pt cada uno, ver NotchTabBar) con su margen y un respiro. Con tres de un lado alcanza el
    /// lugar de dos: se angostan (`NotchGeometry.tabIconWidth`).
    private var minimumOpenContentWidth: CGFloat {
        let padding = NotchGeometry.openPadding(for: .agents)
        let side = { (side: NotchTab.Side) -> CGFloat in
            let count = CGFloat(min(2, self.tabs(on: side).count))
            return count * NotchGeometry.tabIconMaxWidth + max(0, count - 1) * 2 + NotchGeometry.tabInset(for: .agents) + 10
        }
        return notchSize.width + side(.left) + side(.right) - padding.leading - padding.trailing
    }

    // MARK: - Escribir en el notch

    /// Estás escribiendo una respuesta en el notch: el panel tiene el teclado y el notch no se cierra
    /// al sacar el cursor.
    private(set) var isTyping = false
    /// La ventana del notch toma (o suelta) el teclado.
    var onKeyboardChange: ((Bool) -> Void)?

    func setTyping(_ typing: Bool) {
        guard typing != isTyping else { return }
        isTyping = typing
        onKeyboardChange?(typing)
        // Dejaste de escribir con el cursor afuera: se cierra como cuando lo sacas (salvo que lo haya
        // abierto un aviso, que se cierra solo al contestar).
        if !typing, state == .open, !isPointerInside, !isOpenedByAlert { hoverChanged(false) }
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
        withAnimation(NotchAnimation.tabSwitch) {
            tab = newTab
            if newTab != .agents { agentsExpandedSize = nil }
        }
        if newTab == .agents, state == .open { markFinishesSeen() }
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

    /// Agentes que terminaron (o fallaron) con el notch cerrado, del más viejo al más nuevo. El notch
    /// no se abre solo: las alas los muestran, con cuántos son, hasta que lo abras tú.
    private var finishNotices: [AgentFinishNotice] = []
    /// Los que siguen sin ver. Si a uno le volviste a escribir en la terminal (trabaja o te espera),
    /// ya lo viste. Si su sesión se borró, el aviso sigue.
    var unseenFinishes: [AgentFinishNotice] {
        finishNotices.filter { notice in
            guard let session = agents.sessions[notice.sessionID] else { return true }
            return !session.state.isWorking && session.state != .waiting
        }
    }

    /// Estás viendo el área de agentes: se muestra el último que terminó y los avisos ya se vieron.
    private func markFinishesSeen() {
        if let latest = unseenFinishes.last, !isOpenedByAlert { agents.focus(latest.sessionID) }
        finishNotices.removeAll()
    }

    /// El notch se abrió solo por un aviso, no porque pasaste el cursor.
    private(set) var isOpenedByAlert = false
    /// Cierre automático del aviso (aparte de `pending`, para no cortar una apertura a medias).
    private var alertTask: Task<Void, Never>?
    /// Cuánto queda abierto un aviso que no pide nada.
    private static let alertDuration: Duration = .seconds(5)

    /// El agente terminó, falló o te necesita:
    /// - Terminó o falló: con el notch cerrado no se abre. Sale la explosión y las alas muestran el
    ///   agente con un ✓ (o una ✕) hasta que lo abras.
    /// - Te necesita: se abre solo en el área de agentes y queda abierto hasta que respondas (o pases
    ///   el cursor y lo saques).
    /// - Si lo abriste tú, no te cambia de área: solo suena.
    private func presentAlert(_ alert: AgentAlert, openAfter delay: Duration? = nil) {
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
            if alert.kind != .waiting {
                let agent = agents.sessions[alert.sessionID]?.agent ?? .claude
                finishNotices.removeAll { $0.sessionID == alert.sessionID }
                finishNotices.append(AgentFinishNotice(sessionID: alert.sessionID, agent: agent,
                                                       failed: alert.kind == .error))
                return
            }
            guard let delay else {
                openForAlert(alert)
                return
            }
            // Con la onda en marcha, espera y vuelve a mirar cómo está el notch: si pasaste el
            // cursor, `hoverChanged` cancela esta tarea y el notch lo abres tú.
            pending?.cancel()
            pending = Task { [weak self] in
                try? await Task.sleep(for: delay)
                guard let self, !Task.isCancelled else { return }
                self.openForAlert(alert)
            }
        case .open:
            guard isOpenedByAlert else { return }
            show(.agents)
            agents.focus(alert.sessionID)
            scheduleAlertClose(after: alert.kind == .waiting ? nil : Self.alertDuration)
        }
    }

    /// Abre el notch por un aviso, en el área de agentes. Se comprueba el estado justo antes: si ya
    /// está abierto (o lo estás abriendo con el cursor), no se toca nada, para no abrir dos veces ni
    /// cambiarte de área ni dejarlo marcado como abierto por el aviso.
    private func openForAlert(_ alert: AgentAlert) {
        guard state == .closed, !isFileDragActive, !isPointerInside, !isHovering else { return }
        tabDirection = tab.rawValue < NotchTab.agents.rawValue ? 1 : -1
        tab = .agents
        isOpenedByAlert = true
        pending?.cancel()
        pending = Task { await open() }
        // Se muestra el agente que avisó (no otro que esté trabajando) mientras siga abierto.
        agents.focus(alert.sessionID)
        scheduleAlertClose(after: alert.kind == .waiting ? nil : Self.alertDuration)
    }

    /// Respondiste en la terminal (o se cerró la sesión): si el notch se abrió por el aviso, se cierra.
    private func alertResolved() {
        scheduleAlertClose(after: .milliseconds(1300))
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
        // `isLevelShown` y no `level == nil`: `level` sigue puesto mientras la forma se recoge, y la luz
        // del agente tiene que volver en cuanto la del nivel empieza a irse, no un segundo después.
        guard NotchSettings.edgeGlowEnabled, !isGreeting, state == .closed, !isLevelShown, dictation == nil,
              agents.isActive,
              let session = agents.current else { return nil }
        // Con varios proveedores la luz usa el azul de Notchly. Si alguno te espera, late en amarillo.
        let mixed = agents.isMixedTeam
        if mixed ? agents.teamState == .waiting : session.state == .waiting {
            return NotchEdgeGlow(color: .yellow, pulses: true)
        }
        if mixed { return NotchEdgeGlow(color: NotchMascot.blue, pulses: false, isMascot: true) }
        return NotchEdgeGlow(color: session.agent.color, pulses: false, palette: session.agent.lightPalette)
    }

    /// Al terminar una tarea: una onda en el color del agente, o en azul si trabajaban varios proveedores. Si falló, en rojo.
    /// Devuelve si salió una onda (con ajuste apagado o si el agente solo te espera, no sale).
    @discardableResult
    private func rippleIfNeeded(for alert: AgentAlert) -> Bool {
        guard NotchSettings.rippleEnabled, alert.kind != .waiting else { return false }
        let color = alert.kind == .error ? Color.red
            : alert.fromTeam ? NotchMascot.blue
            : (agents.sessions[alert.sessionID]?.agent.burstColor ?? .white)
        let ripple = NotchRipple(color: color, origin: bodySize)
        ripples.append(ripple)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(NotchRipple.lifetime + 0.2))
            self?.ripples.removeAll { $0.id == ripple.id }
        }
        return true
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
            withAnimation(NotchAnimation.peek) {
                cancelTrackBanner()
                isPeekShown = false
            }
        }
    }

    /// Red de seguridad: con el notch cerrado y algo en vivo, las alas tienen que estar a la vista. La vista lo
    /// llama cuando un agente se pone a trabajar o te espera: `liveActivityChanged` solo reacciona cuando
    /// `hasLiveActivity` cambia, y puede seguir en `true` mientras las alas ya se recogieron.
    func peekIfNeeded() {
        guard state == .closed, hasLiveActivity, !isPeekShown || !isPeekContentVisible else { return }
        peekTask?.cancel()
        showPeek()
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

    /// La carátula abre Música aunque el hover sobre el notch abriría Agentes.
    func openMusic() { open(.music) }

    func open(_ tab: NotchTab) {
        pending?.cancel()
        select(tab)
        pending = Task { await open() }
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
            // Escribiendo una respuesta, tampoco (el cursor suele irse mientras tecleas).
            guard !isFileDragActive, !isTyping else { return }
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
        if agents.isActive || !unseenFinishes.isEmpty { return .agents }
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
        // La tarjeta de la descarga ya cumplió: al cerrar no vuelve.
        cardTask?.cancel()
        // Pasaste el cursor por la tarjeta del límite: se abre en el área de agentes, con el uso.
        if usageCard != nil {
            usageCardTask?.cancel()
            tabDirection = tab.rawValue < NotchTab.agents.rawValue ? 1 : -1
            tab = .agents
        }
        // En otra área (tocaste la carátula, por ejemplo) los avisos siguen sin ver.
        if tab == .agents { markFinishesSeen() }
        transition += 1
        let current = transition
        // El contenido de las alas se va primero; la forma crece vacía.
        withAnimation(NotchAnimation.contentOut) { isPeekContentVisible = false }
        withAnimation(NotchAnimation.open) {
            cancelTrackBanner()
            isCompactBackground = false
            state = .open
            isPeekShown = false
            downloadCard = nil
            showsWelcome = false
            usageCard = nil
        }
        isGreeting = false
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
            agentsExpandedSize = nil
        }
        isOpenedByAlert = false
        if isTyping {
            isTyping = false
            onKeyboardChange?(false)
        }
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
