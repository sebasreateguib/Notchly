import SwiftUI

@main
struct NotchyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @AppStorage(NotchSettings.glassBottomKey) private var glassBottom = NotchSettings.glassBottomDefault

    var body: some Scene {
        // App sin Dock (LSUIElement): el único menú es este icono en la barra.
        MenuBarExtra("Notchy", systemImage: "capsule.fill") {
            Toggle("Parte de abajo de cristal (Liquid Glass)", isOn: $glassBottom)
            Divider()
            Button("Salir de Notchy") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        }
    }
}
