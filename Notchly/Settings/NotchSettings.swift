import Foundation

/// Claves de preferencias (UserDefaults / @AppStorage), en un solo lugar.
enum NotchSettings {
    /// Desde Ajustes → Shelf → Vaciar.
    static let clearShelfNotification = Notification.Name("com.notchly.clearShelf")

    /// Parte de abajo del notch abierto en Liquid Glass transparente (solo macOS 26+).
    static let glassBottomKey = "glassBottom"
    static let glassBottomDefault = true

    /// Overlay de música a pantalla completa cuando la Mac está bloqueada.
    static let lockScreenPlayerKey = "lockScreenPlayer"
    static let lockScreenPlayerDefault = true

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

    /// Cómo se ve el cristal del mini reproductor de la pantalla bloqueada (`LockScreenGlass.Look`).
    static let lockScreenGlassKey = "lockScreenGlass"
    static let lockScreenGlassDefault = LockScreenGlass.Look.liquid.rawValue

    /// Efectos de luz de los agentes (NotchEffectsView).
    static let rippleKey = "agentRipple"
    static let edgeGlowKey = "agentEdgeGlow"
    static let lightEffectsDefault = true

    static var rippleEnabled: Bool {
        UserDefaults.standard.object(forKey: rippleKey) as? Bool ?? lightEffectsDefault
    }

    static var edgeGlowEnabled: Bool {
        UserDefaults.standard.object(forKey: edgeGlowKey) as? Bool ?? lightEffectsDefault
    }

    /// Cómo se ve el cristal de la parte de abajo del notch abierto (`LockScreenGlass.Look`).
    static let notchGlassKey = "notchGlass"
    static let notchGlassDefault = LockScreenGlass.Look.liquid.rawValue

    /// Qué se ve en el ala derecha mientras un agente trabaja (`AgentActivityIndicator.Style`).
    static let agentIndicatorKey = "agentIndicator"
    static let agentIndicatorDefault = "pixels"
}
