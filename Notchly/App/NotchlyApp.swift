import SwiftUI

@main
struct NotchlyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // App sin Dock (LSUIElement): el único menú es este icono en la barra.
        MenuBarExtra {
            OpenSettingsButton()
            Divider()
            Button("Quit Notchly") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        } label: {
            // La mascota de Notchly (NotchMascot), en monocromo como los demás iconos de la barra.
            Image(nsImage: NotchMascot.menuBarIcon)
        }

        Settings {
            SettingsView()
        }
    }
}

/// Abre Ajustes y trae la ventana al frente. Notchly no tiene icono en el Dock: sin `activate`,
/// la ventana abriría detrás de la app que estás usando (sobre todo si ya estaba abierta).
private struct OpenSettingsButton: View {
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Button("Settings…") {
            NSApp.activate()
            openSettings()
        }
        .keyboardShortcut(",")
    }
}
