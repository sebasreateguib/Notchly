import Foundation

/// Claves de preferencias (UserDefaults / @AppStorage), en un solo lugar.
enum NotchSettings {
    /// Parte de abajo del notch abierto en Liquid Glass transparente (solo macOS 26+).
    static let glassBottomKey = "glassBottom"
    static let glassBottomDefault = true
}
