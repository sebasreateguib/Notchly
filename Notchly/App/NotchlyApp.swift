import SwiftUI

@main
struct NotchlyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // App sin Dock (LSUIElement): el único menú es este icono en la barra.
        MenuBarExtra {
            Button("Settings…") { SettingsWindowController.shared.show() }
                .keyboardShortcut(",")
            Divider()
            Button("Quit Notchly") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        } label: {
            // La mascota de Notchly (NotchMascot), en monocromo como los demás iconos de la barra.
            Image(nsImage: NotchMascot.menuBarIcon)
        }
    }
}
