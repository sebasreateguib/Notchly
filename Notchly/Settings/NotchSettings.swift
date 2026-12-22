import Foundation

/// Claves de preferencias (UserDefaults / @AppStorage), en un solo lugar.
enum NotchSettings {
    /// Desde Ajustes → Shelf → Vaciar.
    static let clearShelfNotification = Notification.Name("com.notchly.clearShelf")

    /// El icono de Notchly en la barra de menús.
    static let showMenuBarIconKey = "showMenuBarIcon"
    static let showMenuBarIconDefault = true

    /// Parte de abajo del notch abierto en Liquid Glass transparente (solo macOS 26+).
    static let glassBottomKey = "glassBottom"
    static let glassBottomDefault = true

    /// Overlay de música a pantalla completa cuando la Mac está bloqueada.
    static let lockScreenPlayerKey = "lockScreenPlayer"
    static let lockScreenPlayerDefault = true

    static var lockScreenPlayer: Bool {
        UserDefaults.standard.object(forKey: lockScreenPlayerKey) as? Bool ?? lockScreenPlayerDefault
    }

    /// Letra sincronizada en una columna a la derecha de la pantalla bloqueada (se busca en LRCLIB,
    /// que recibe título, artista, álbum y duración de la canción).
    static let lockScreenLyricsKey = "lockScreenLyrics"
    static let lockScreenLyricsDefault = true

    static var lockScreenLyrics: Bool {
        UserDefaults.standard.object(forKey: lockScreenLyricsKey) as? Bool ?? lockScreenLyricsDefault
    }

    /// Si la columna de letras se ve ahora en la pantalla bloqueada (botón abajo a la derecha). Es aparte
    /// de `lockScreenLyrics`: ocultar la columna no deja de buscar letras, así el botón sigue ahí. Cada
    /// bloqueo empieza sin ella.
    static let lockScreenLyricsShownKey = "lockScreenLyricsShown"
    static let lockScreenLyricsShownDefault = false

    /// Dejaste el reproductor reducido (con un clic): el próximo bloqueo empieza así. Una tecla para
    /// escribir la contraseña también lo reduce, pero no cuenta.
    static let lockScreenStartsMiniKey = "lockScreenStartsMini"

    static var lockScreenStartsMini: Bool {
        get { UserDefaults.standard.bool(forKey: lockScreenStartsMiniKey) }
        set { UserDefaults.standard.set(newValue, forKey: lockScreenStartsMiniKey) }
    }

    /// Carátula animada (video en loop) en la pantalla bloqueada, para los álbumes que Apple Music
    /// publica con una. Se descarga de music.apple.com y necesita la carátula en alta resolución.
    static let motionArtworkKey = "motionArtwork"
    static let motionArtworkDefault = true

    static var motionArtwork: Bool {
        UserDefaults.standard.object(forKey: motionArtworkKey) as? Bool ?? motionArtworkDefault
    }

    /// Buscar la carátula en alta resolución en iTunes (le dice a Apple qué canción suena).
    static let hiResArtworkKey = "hiResArtwork"
    static let hiResArtworkDefault = true

    static var hiResArtwork: Bool {
        UserDefaults.standard.object(forKey: hiResArtworkKey) as? Bool ?? hiResArtworkDefault
    }

    /// Vibración del trackpad al desplegar el notch.
    static let hapticsKey = "haptics"
    static let hapticsDefault = true

    static var haptics: Bool {
        UserDefaults.standard.object(forKey: hapticsKey) as? Bool ?? hapticsDefault
    }

    /// Columna de calendario en el notch abierto.
    static let showCalendarKey = "showCalendar"
    static let showCalendarDefault = true

    /// Oculta los eventos de todo el día (cumpleaños, feriados…).
    static let hideAllDayEventsKey = "hideAllDayEvents"
    static let hideAllDayEventsDefault = false

    /// El área de GitHub en el notch abierto. De fábrica, solo si `gh` está instalado: sin él no hay qué mostrar.
    static let showGitHubKey = "showGitHub"
    static let showGitHubDefault = GitHubCLI.executable != nil

    /// Avisos de agentes: el notch se abre solo cuando el agente termina, falla o te necesita.
    static let agentAlertDoneKey = "agentAlertDone"
    static let agentAlertErrorKey = "agentAlertError"
    static let agentAlertWaitingKey = "agentAlertWaiting"
    static let agentAlertSoundKey = "agentAlertSound"
    static let agentAlertDefault = true

    static func agentAlertEnabled(_ kind: AgentAlert.Kind) -> Bool {
        let key = switch kind {
        case .done: agentAlertDoneKey
        case .error: agentAlertErrorKey
        case .waiting: agentAlertWaitingKey
        }
        return UserDefaults.standard.object(forKey: key) as? Bool ?? agentAlertDefault
    }

    static var agentAlertSound: Bool {
        UserDefaults.standard.object(forKey: agentAlertSoundKey) as? Bool ?? agentAlertDefault
    }

    /// Contestar los permisos de los agentes desde el notch (Allow / Deny).
    static let permissionsFromNotchKey = "permissionsFromNotch"
    static let permissionsFromNotchDefault = true

    static var permissionsFromNotch: Bool {
        UserDefaults.standard.object(forKey: permissionsFromNotchKey) as? Bool ?? permissionsFromNotchDefault
    }

    /// Contestar las preguntas de Claude Code (`AskUserQuestion`) desde el notch.
    static let questionsFromNotchKey = "questionsFromNotch"
    static let questionsFromNotchDefault = true

    static var questionsFromNotch: Bool {
        UserDefaults.standard.object(forKey: questionsFromNotchKey) as? Bool ?? questionsFromNotchDefault
    }

    /// Los límites de Claude desde tu cuenta (ver `ClaudeAccountLimits`): lee del llavero la credencial
    /// de Claude Code y consulta a Anthropic. Apagado de fábrica.
    static let claudeAccountLimitsKey = "claudeAccountLimits"
    static let claudeAccountLimitsDefault = false

    static var claudeAccountLimits: Bool {
        UserDefaults.standard.object(forKey: claudeAccountLimitsKey) as? Bool ?? claudeAccountLimitsDefault
    }

    /// Los límites de Codex desde tu cuenta (ver `CodexAccountLimits`): lee el inicio de sesión que Codex
    /// guardó en `~/.codex/auth.json` y consulta a ChatGPT. Apagado de fábrica.
    static let codexAccountLimitsKey = "codexAccountLimits"
    static let codexAccountLimitsDefault = false

    static var codexAccountLimits: Bool {
        UserDefaults.standard.object(forKey: codexAccountLimitsKey) as? Bool ?? codexAccountLimitsDefault
    }

    /// Cómo se ve el cristal del mini reproductor de la pantalla bloqueada (`LockScreenGlass.Look`).
    static let lockScreenGlassKey = "lockScreenGlass"
    static let lockScreenGlassDefault = LockScreenGlass.Look.liquid.rawValue

    /// Sin light mode, el avance de las descargas en el notch y la tarjeta del archivo al terminar.
    static let downloadsKey = "downloads"
    static let downloadsDefault = true

    static var downloadsEnabled: Bool {
        UserDefaults.standard.object(forKey: downloadsKey) as? Bool ?? downloadsDefault
    }

    /// Light mode: todos los efectos de luz alrededor del notch (NotchEffectsView), es decir la línea
    /// del volumen y el brillo y las luces de los agentes. Apagado, el notch se ve sin luces.
    static let lightModeKey = "lightMode"
    static let lightModeDefault = false

    static var lightMode: Bool {
        UserDefaults.standard.object(forKey: lightModeKey) as? Bool ?? lightModeDefault
    }

    /// La animación de «hello». Prendida de fábrica, pero solo sale la primera vez que se abre la app
    /// (`welcomeShownKey`); apagarla y prenderla en Ajustes la vuelve a armar para una vez más.
    static let welcomeKey = "welcomeAnimation"
    static let welcomeDefault = true
    static let welcomeShownKey = "welcomeShown"

    static var welcomeEnabled: Bool {
        UserDefaults.standard.object(forKey: welcomeKey) as? Bool ?? welcomeDefault
    }

    /// Toca mostrar el «hello» en este arranque: está prendido y todavía no se vio.
    static var welcomeDue: Bool {
        welcomeEnabled && !UserDefaults.standard.bool(forKey: welcomeShownKey)
    }

    /// Clic al moverse la línea de volumen o de brillo. Prendido de fábrica.
    static let levelClickKey = "levelClick"
    static let levelClickDefault = true

    static var levelClick: Bool {
        UserDefaults.standard.object(forKey: levelClickKey) as? Bool ?? levelClickDefault
    }

    /// Efectos de luz de los agentes (NotchEffectsView). Solo cuentan con el light mode prendido.
    static let rippleKey = "agentRipple"
    static let edgeGlowKey = "agentEdgeGlow"
    static let lightEffectsDefault = true

    static var rippleEnabled: Bool {
        lightMode && (UserDefaults.standard.object(forKey: rippleKey) as? Bool ?? lightEffectsDefault)
    }

    static var edgeGlowEnabled: Bool {
        lightMode && (UserDefaults.standard.object(forKey: edgeGlowKey) as? Bool ?? lightEffectsDefault)
    }

    /// Cómo se ve el cristal de la parte de abajo del notch abierto (`LockScreenGlass.Look`).
    static let notchGlassKey = "notchGlass"
    static let notchGlassDefault = LockScreenGlass.Look.liquid.rawValue

    /// Qué se ve en el ala derecha mientras un agente trabaja (`AgentActivityIndicator.Style`).
    static let agentIndicatorKey = "agentIndicator"
    static let agentIndicatorDefault = "pixels"

    /// Mostrar en el notch los cambios de volumen y brillo.
    static let levelHUDKey = "levelHUD"
    static let levelHUDDefault = true

    static var levelHUDEnabled: Bool {
        UserDefaults.standard.object(forKey: levelHUDKey) as? Bool ?? levelHUDDefault
    }

    /// Avisar en el notch cuando se activa o se desactiva el Caps Lock.
    static let capsLockHUDKey = "capsLockHUD"
    static let capsLockHUDDefault = true

    static var capsLockHUDEnabled: Bool {
        UserDefaults.standard.object(forKey: capsLockHUDKey) as? Bool ?? capsLockHUDDefault
    }

    /// Avisar en el notch cuando copias un texto o una imagen.
    static let copyHUDKey = "copyHUD"
    static let copyHUDDefault = true

    static var copyHUDEnabled: Bool {
        UserDefaults.standard.object(forKey: copyHUDKey) as? Bool ?? copyHUDDefault
    }

    /// Avisar en el notch cuando pegas con ⌘V.
    static let pasteHUDKey = "pasteHUD"
    static let pasteHUDDefault = true

    static var pasteHUDEnabled: Bool {
        UserDefaults.standard.object(forKey: pasteHUDKey) as? Bool ?? pasteHUDDefault
    }

    /// Avisar en el notch cuando tocas Shift solo.
    static let shiftHUDKey = "shiftHUD"
    static let shiftHUDDefault = true

    static var shiftHUDEnabled: Bool {
        UserDefaults.standard.object(forKey: shiftHUDKey) as? Bool ?? shiftHUDDefault
    }

    /// Al cambiar de canción, el notch cerrado crece un momento y muestra «♪ Título — Artista».
    static let trackBannerKey = "trackBanner"
    static let trackBannerDefault = true

    static var trackBannerEnabled: Bool {
        UserDefaults.standard.object(forKey: trackBannerKey) as? Bool ?? trackBannerDefault
    }

    /// Mostrar en el notch cuando se conecta el cargador.
    static let chargeHUDKey = "chargeHUD"
    static let chargeHUDDefault = true

    static var chargeHUDEnabled: Bool {
        UserDefaults.standard.object(forKey: chargeHUDKey) as? Bool ?? chargeHUDDefault
    }

    /// Avisar en el notch cuando la carga baja del umbral y cuando se activa el modo de bajo consumo.
    static let batteryAlertsKey = "batteryAlerts"
    static let batteryAlertsDefault = true

    static var batteryAlertsEnabled: Bool {
        UserDefaults.standard.object(forKey: batteryAlertsKey) as? Bool ?? batteryAlertsDefault
    }

    /// Cómo se ve el aviso de batería baja: la tarjeta con detalle o la cápsula compacta.
    static let lowBatteryStyleKey = "lowBatteryStyle"
    /// Un sonido con el aviso de batería baja.
    static let lowBatterySoundKey = "lowBatterySound"
    static let lowBatterySoundDefault = true
    /// El porcentaje que dispara el aviso de batería baja (5–50).
    static let lowBatteryThresholdKey = "lowBatteryThreshold"
    static let lowBatteryThresholdDefault = 20
    /// Avisar cuando la batería termina de cargar (100 % con el cargador puesto).
    static let fullBatteryAlertKey = "fullBatteryAlert"
    static let fullBatteryAlertDefault = true
    static let fullBatteryStyleKey = "fullBatteryStyle"

    static var lowBatteryStyle: BatteryAlertStyle { style(lowBatteryStyleKey, .standard) }
    static var fullBatteryStyle: BatteryAlertStyle { style(fullBatteryStyleKey, .standard) }
    static var lowBatterySound: Bool { bool(lowBatterySoundKey, lowBatterySoundDefault) }
    static var fullBatteryAlert: Bool { bool(fullBatteryAlertKey, fullBatteryAlertDefault) }

    static var lowBatteryThreshold: Int {
        let value = UserDefaults.standard.object(forKey: lowBatteryThresholdKey) as? Int ?? lowBatteryThresholdDefault
        return min(50, max(5, value))
    }

    /// Mostrar en el notch mientras algo graba la pantalla (ScreenRecordingMonitor).
    static let screenRecordingKey = "screenRecording"
    static let screenRecordingDefault = true
    static let screenRecordingStyleKey = "screenRecordingStyle"

    static var screenRecording: Bool { bool(screenRecordingKey, screenRecordingDefault) }
    static var screenRecordingStyle: ScreenRecordingStyle { style(screenRecordingStyleKey, .timer) }

    /// Mostrar en el notch mientras estás conectado al hotspot de tu iPhone (HotspotMonitor).
    static let hotspotKey = "hotspot"
    static let hotspotDefault = true
    static let hotspotStyleKey = "hotspotStyle"

    static var hotspot: Bool { bool(hotspotKey, hotspotDefault) }
    static var hotspotStyle: HotspotStyle { style(hotspotStyleKey, .minimal) }

    /// Mostrar en el notch cuando se conectan unos audífonos Bluetooth (HeadphonesMonitor). La primera
    /// vez, macOS pide permiso de Bluetooth.
    static let headphonesKey = "headphones"
    static let headphonesDefault = true
    static let headphonesStyleKey = "headphonesStyle"
    static let headphonesBatteryStyleKey = "headphonesBatteryStyle"

    static var headphones: Bool { bool(headphonesKey, headphonesDefault) }
    static var headphonesStyle: HeadphonesStyle { style(headphonesStyleKey, .compact) }
    static var headphonesBatteryStyle: HeadphonesBatteryStyle { style(headphonesBatteryStyleKey, .percent) }

    /// Face ID en la pantalla bloqueada (FaceIDController): un botón que, al tocarlo, busca tu cara con
    /// la cámara y escribe tu contraseña. Apagado hasta que lo configuras.
    static let faceIDKey = "faceID"
    static let faceIDDefault = false
    static let faceIDStyleKey = "faceIDStyle"
    /// Pedir un parpadeo antes de desbloquear: una foto no parpadea.
    static let faceIDBlinkKey = "faceIDBlink"
    static let faceIDBlinkDefault = true

    /// Cuándo registraste tu cara (o `nil` si la borraste). Ajustes lo cambia y así FaceIDController se
    /// entera: la cara y la contraseña están en el llavero, que no avisa.
    static let faceIDEnrolledAtKey = "faceIDEnrolledAt"

    static var faceID: Bool { bool(faceIDKey, faceIDDefault) }
    static var faceIDStyle: FaceIDStyle { style(faceIDStyleKey, .expanded) }
    static var faceIDBlink: Bool { bool(faceIDBlinkKey, faceIDBlinkDefault) }

    /// Avisar en el notch cuando el límite de la sesión (5 h) de Claude o Codex llega al 80 %, al 90 % y
    /// cuando se acaba (UsageLimitMonitor).
    static let usageLimitAlertsKey = "usageLimitAlerts"
    static let usageLimitAlertsDefault = true

    static var usageLimitAlertsEnabled: Bool {
        UserDefaults.standard.object(forKey: usageLimitAlertsKey) as? Bool ?? usageLimitAlertsDefault
    }

    /// Sonidos de teclado mecánico al teclear (KeySoundService).
    static let keySoundsKey = "keySounds"
    static let keySoundsDefault = false
    static let keySoundsPackKey = "keySoundsPack"
    static let keySoundsPackDefault = "cherrymx-blue-abs"
    static let keySoundsVolumeKey = "keySoundsVolume"
    static let keySoundsVolumeDefault = 0.6

    static var keySoundsEnabled: Bool {
        UserDefaults.standard.object(forKey: keySoundsKey) as? Bool ?? keySoundsDefault
    }

    static var keySoundsPack: String {
        UserDefaults.standard.string(forKey: keySoundsPackKey) ?? keySoundsPackDefault
    }

    static var keySoundsVolume: Double {
        UserDefaults.standard.object(forKey: keySoundsVolumeKey) as? Double ?? keySoundsVolumeDefault
    }

    /// Tendedero: capturas y lo que copias cuelgan de una cuerda bajo la barra de menús.
    static let clotheslineKey = "clothesline"
    static let clotheslineScreenshotsKey = "clotheslineScreenshots"
    static let clotheslineNotesKey = "clotheslineNotes"
    static let clotheslineLinksKey = "clotheslineLinks"
    static let clotheslineDefault = true
    static let clotheslineAppearanceKey = "clotheslineAppearance"
    static let clotheslineAppearanceDefault = ClotheslineAppearance.system.rawValue
    /// Cómo cuelga: el cable de acero junto al borde derecho o la cuerda que sale del notch.
    static let clotheslineStyleKey = "clotheslineStyle"
    static let clotheslineStyleDefault = ClotheslineStyle.wire.rawValue
    /// Las capturas van a la carpeta de Notchly en vez del Escritorio (ver ScreenshotInbox).
    static let clotheslineInboxKey = "clotheslineInbox"
    static let clotheslineInboxDefault = false
    /// Desde Ajustes → Clothesline → Delete All: descuelga las que se fueron a la Papelera.
    static let screenshotsTrashedNotification = Notification.Name("com.notchly.screenshotsTrashed")
    /// Desde Ajustes → Clothesline → Delete All de los textos: descuelga las notas y los links.
    static let copiedTextsDeletedNotification = Notification.Name("com.notchly.copiedTextsDeleted")

    static var clothesline: Bool { bool(clotheslineKey, clotheslineDefault) }
    static var clotheslineScreenshots: Bool { clothesline && bool(clotheslineScreenshotsKey, clotheslineDefault) }
    static var clotheslineNotes: Bool { clothesline && bool(clotheslineNotesKey, clotheslineDefault) }
    static var clotheslineLinks: Bool { clothesline && bool(clotheslineLinksKey, clotheslineDefault) }
    static var clotheslineInbox: Bool { clotheslineScreenshots && bool(clotheslineInboxKey, clotheslineInboxDefault) }

    static var clotheslineAppearance: ClotheslineAppearance {
        UserDefaults.standard.string(forKey: clotheslineAppearanceKey)
            .flatMap(ClotheslineAppearance.init) ?? .system
    }

    static var clotheslineStyle: ClotheslineStyle {
        UserDefaults.standard.string(forKey: clotheslineStyleKey)
            .flatMap(ClotheslineStyle.init) ?? .wire
    }

    /// Dictado: mantener una tecla, hablar y que el texto se escriba donde está el cursor. Apagado de
    /// fábrica: pide el micrófono y bajar el modelo.
    static let dictationEnabledKey = "dictation"
    static let dictationDefault = false
    static let dictationHotKeyKey = "dictationKey"
    /// El doble tic al empezar a escuchar (DictationSound).
    static let dictationSoundKey = "dictationSound"
    static let dictationSoundDefault = true
    /// Palabras que el modelo tiene que reconocer bien, separadas por comas.
    static let dictationWordsKey = "dictationWords"
    static let dictationWordsDefault = "commit, push, pull request, branch, merge, main, rebase, deploy, GitHub, README, Claude, Codex, SwiftUI, Notchly"

    static var dictation: Bool { bool(dictationEnabledKey, dictationDefault) }
    static var dictationSound: Bool { bool(dictationSoundKey, dictationSoundDefault) }
    static var dictationKey: DictationKey { style(dictationHotKeyKey, .rightCommand) }
    static var dictationWords: [String] {
        (UserDefaults.standard.string(forKey: dictationWordsKey) ?? dictationWordsDefault)
            .split(whereSeparator: { $0 == "," || $0.isNewline })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    private static func bool(_ key: String, _ fallback: Bool) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? fallback
    }

    private static func style<Style: RawRepresentable<String>>(_ key: String, _ fallback: Style) -> Style {
        UserDefaults.standard.string(forKey: key).flatMap(Style.init) ?? fallback
    }
}

// MARK: - Estilos de los avisos

/// El aviso de batería baja o llena: la tarjeta con detalle o la cápsula, como la de cargar.
enum BatteryAlertStyle: String, CaseIterable, Identifiable {
    case standard
    case compact

    var id: String { rawValue }
    var name: String { self == .standard ? "Standard" : "Compact" }
}

/// La grabación de pantalla en las alas: solo el punto rojo, o con el tiempo que lleva.
enum ScreenRecordingStyle: String, CaseIterable, Identifiable {
    case compact
    case timer

    var id: String { rawValue }
    var name: String { self == .compact ? "Compact" : "With Timer" }
}

/// El hotspot en las alas: solo el icono, con «On.» o con la batería del iPhone.
enum HotspotStyle: String, CaseIterable, Identifiable {
    case minimal
    case detailed
    case battery

    var id: String { rawValue }
    var name: String {
        switch self {
        case .minimal: "Minimal"
        case .detailed: "Detailed"
        case .battery: "Battery"
        }
    }
}

/// Los audífonos que se conectan (DynamicNotch: `BluetoothAppearanceStyle`): en las alas, o una tarjeta
/// con el nombre y un anillo de batería.
enum HeadphonesStyle: String, CaseIterable, Identifiable {
    case compact
    case detailed

    var id: String { rawValue }
    var name: String { self == .compact ? "Compact" : "Detailed" }
}

/// La batería de los audífonos en el estilo compacto (DynamicNotch: `BluetoothBatteryIndicatorStyle`).
enum HeadphonesBatteryStyle: String, CaseIterable, Identifiable {
    case percent
    case circle

    var id: String { rawValue }
    var name: String { self == .percent ? "Percent" : "Circle" }
}

/// Face ID en el notch: una tarjeta cuadrada con el escaneo, o el candado y la cara en las alas
/// durante todo el bloqueo.
enum FaceIDStyle: String, CaseIterable, Identifiable {
    case expanded
    case compact

    var id: String { rawValue }
    var name: String { self == .expanded ? "Expanded" : "Compact in Lock" }
}
