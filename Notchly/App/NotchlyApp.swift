import SwiftUI

@main
struct NotchlyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    @AppStorage(NotchSettings.showMenuBarIconKey) private var showMenuBarIcon = NotchSettings.showMenuBarIconDefault

    /// El icono sigue a la opción, nunca al revés: `MenuBarExtra` también escribe aquí su propio estado y, la
    /// primera vez que se apagaba después de abrir Notchly, la volvía a encender.
    private var isIconInserted: Binding<Bool> {
        Binding { showMenuBarIcon } set: { _ in }
    }

    var body: some Scene {
        // App sin Dock (LSUIElement): el único menú es este icono en la barra. Se puede ocultar (Ajustes →
        // General); entonces, a los Ajustes se llega abriendo Notchly otra vez (ver AppDelegate).
        MenuBarExtra(isInserted: isIconInserted) {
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
