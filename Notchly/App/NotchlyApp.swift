import SwiftUI

@main
struct NotchlyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @AppStorage(NotchSettings.glassBottomKey) private var glassBottom = NotchSettings.glassBottomDefault
    @AppStorage(NotchSettings.lockScreenPlayerKey) private var lockScreenPlayer = NotchSettings.lockScreenPlayerDefault
    @AppStorage(NotchSettings.hiResArtworkKey) private var hiResArtwork = NotchSettings.hiResArtworkDefault
    @AppStorage(NotchSettings.hapticsKey) private var haptics = NotchSettings.hapticsDefault
    @AppStorage(NotchSettings.showCalendarKey) private var showCalendar = NotchSettings.showCalendarDefault
    @AppStorage(NotchSettings.hideAllDayEventsKey) private var hideAllDayEvents = NotchSettings.hideAllDayEventsDefault

    var body: some Scene {
        // App sin Dock (LSUIElement): el único menú es este icono en la barra.
        MenuBarExtra("Notchly", systemImage: "capsule.fill") {
            Toggle("Parte de abajo de cristal (Liquid Glass)", isOn: $glassBottom)
            Toggle("Vibración al abrir el notch", isOn: $haptics)
            Toggle("Carátula en pantalla bloqueada", isOn: $lockScreenPlayer)
            Toggle("Carátulas en alta calidad (busca en iTunes)", isOn: $hiResArtwork)
            Button("Probar pantalla bloqueada") {
                NotificationCenter.default.post(name: LockScreenWindowController.previewNotification, object: nil)
            }
            Divider()
            Toggle("Mostrar calendario", isOn: $showCalendar)
            Toggle("Ocultar eventos de todo el día", isOn: $hideAllDayEvents)
                .disabled(!showCalendar)
            Divider()
            Button("Salir de Notchly") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        }
    }
}
