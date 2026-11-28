import Foundation
import os

/// Deja el helper de hooks (`notchly-hook`, ver tools/notchly-hook.c) en una ruta fija:
/// `~/Library/Application Support/com.notchly.Notchly/bin/notchly-hook`.
///
/// Los hooks de Claude Code apuntan a esa ruta y no a la app, así siguen funcionando aunque muevas
/// o vuelvas a compilar Notchly. Se actualiza cada vez que abre la app.
enum AgentHookInstaller {
    static let helperURL: URL = {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return support.appendingPathComponent("com.notchly.Notchly/bin/notchly-hook")
    }()

    private static let log = Logger(subsystem: "com.notchly.Notchly", category: "AgentHooks")

    /// Copia el helper que viene dentro de la app (Contents/MacOS/notchly-hook) a la ruta fija.
    static func updateHelper() {
        guard let bundled = Bundle.main.executableURL?.deletingLastPathComponent()
            .appendingPathComponent("notchly-hook"),
              FileManager.default.fileExists(atPath: bundled.path) else {
            return log.error("Hook helper not found inside the app")
        }
        let manager = FileManager.default
        do {
            try manager.createDirectory(at: helperURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if manager.contentsEqual(atPath: bundled.path, andPath: helperURL.path) { return }
            let temporary = helperURL.appendingPathExtension("new")
            try? manager.removeItem(at: temporary)
            try manager.copyItem(at: bundled, to: temporary)
            // Reemplazo atómico: un hook que corre justo ahora no ve un archivo a medio copiar.
            _ = try manager.replaceItemAt(helperURL, withItemAt: temporary)
        } catch {
            log.error("Couldn't copy the hook helper: \(error.localizedDescription)")
        }
    }
}
