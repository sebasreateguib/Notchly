import AppKit

// Adaptado de Tendedero (MIT), de Alejandro Buján: https://github.com/alejandrobujan/tendedero
// Copyright (c) 2026 Alejandro Buján. Licencia completa en ThirdPartyLicenses/Tendedero-MIT.txt.

/// "Keep screenshots off the Desktop": Notchly toma el control de dónde van las capturas.
///
/// Cambia los ajustes de capturas de macOS (los del menú Opciones de ⌘⇧5): las capturas se guardan
/// como archivo en la carpeta de Notchly y sin la miniatura flotante, así el archivo se escribe al
/// instante en vez de cinco segundos después. Los valores anteriores se guardan antes y vuelven
/// cuando apagas la opción o cierras Notchly: macOS nunca queda apuntando a una carpeta que nadie mira.
enum ScreenshotInbox {
    private static var domain: CFString { "com.apple.screencapture" as CFString }
    /// macOS 26 y anteriores leen "location"; macOS 27 lee "location-screenshot". Se escriben los dos.
    private static var locationKey: CFString { "location" as CFString }
    private static var screenshotLocationKey: CFString { "location-screenshot" as CFString }
    private static var thumbnailKey: CFString { "show-thumbnail" as CFString }
    /// Si la captura se guarda como archivo o va al portapapeles, a Vista Previa, etc.
    private static var targetKey: CFString { "target" as CFString }
    private static var screenshotTargetKey: CFString { "target-screenshot" as CFString }
    private static let savedKey = "clotheslineInboxSavedSettings"

    static var folder: URL { ClotheslineFolders.screenshots }

    /// Si macOS está mandando las capturas a la carpeta de Notchly ahora mismo.
    static var isApplied: Bool {
        CFPreferencesAppSynchronize(domain)
        guard let current = CFPreferencesCopyAppValue(locationKey, domain) as? String else { return false }
        return URL(fileURLWithPath: (current as NSString).expandingTildeInPath).standardizedFileURL
            == folder.standardizedFileURL
    }

    static func apply() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Nunca guarda los valores de Notchly como "los anteriores" (por ejemplo, después de un cierre
        // inesperado que los dejó puestos).
        if !isApplied {
            var saved: [String: Any] = [:]
            saved["location"] = CFPreferencesCopyAppValue(locationKey, domain) as? String
            saved["locationScreenshot"] = CFPreferencesCopyAppValue(screenshotLocationKey, domain) as? String
            saved["thumbnail"] = CFPreferencesCopyAppValue(thumbnailKey, domain) as? Bool
            saved["target"] = CFPreferencesCopyAppValue(targetKey, domain) as? String
            saved["targetScreenshot"] = CFPreferencesCopyAppValue(screenshotTargetKey, domain) as? String
            UserDefaults.standard.set(saved, forKey: savedKey)
        }
        set(locationKey, folder.path)
        set(screenshotLocationKey, folder.path)
        set(targetKey, "file")
        set(screenshotTargetKey, "file")
        set(thumbnailKey, false)
    }

    static func restore() {
        guard isApplied else { return }
        let saved = UserDefaults.standard.dictionary(forKey: savedKey) ?? [:]
        set(locationKey, saved["location"])
        set(screenshotLocationKey, saved["locationScreenshot"])
        set(targetKey, saved["target"])
        set(screenshotTargetKey, saved["targetScreenshot"])
        set(thumbnailKey, saved["thumbnail"])
        UserDefaults.standard.removeObject(forKey: savedKey)
    }

    // MARK: - La carpeta

    /// Las capturas que hay en la carpeta de Notchly.
    static func screenshots() -> [URL] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        return urls.filter { ScreenshotWatcher.imageExtensions.contains($0.pathExtension.lowercased()) }
    }

    static func showInFinder() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([folder])
    }

    /// Manda a la Papelera todas las capturas de la carpeta de Notchly. Dice cuántas.
    @discardableResult
    static func trashAll() -> Int {
        var count = 0
        for url in screenshots() where (try? FileManager.default.trashItem(at: url, resultingItemURL: nil)) != nil {
            count += 1
        }
        return count
    }

    /// Escribe a través de cfprefsd, así el servicio de capturas lo ve al instante. `nil` borra la
    /// clave y vuelve al valor de macOS.
    private static func set(_ key: CFString, _ value: Any?) {
        CFPreferencesSetAppValue(key, value as CFPropertyList?, domain)
        CFPreferencesAppSynchronize(domain)
    }
}
