import SwiftUI

/// Ventana de ajustes (⌘, o "Ajustes…" en el icono de la barra de menú).
/// Una pestaña por función, con todo lo que se puede prender o apagar.
struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettings()
                .tabItem { Label("General", systemImage: "gearshape") }
            MusicSettings()
                .tabItem { Label("Música", systemImage: "music.note") }
            CalendarSettings()
                .tabItem { Label("Calendario", systemImage: "calendar") }
            ShelfSettings()
                .tabItem { Label("Shelf", systemImage: "tray.full") }
            LockScreenSettings()
                .tabItem { Label("Bloqueo", systemImage: "lock") }
            AboutSettings()
                .tabItem { Label("Acerca de", systemImage: "info.circle") }
        }
        .frame(width: 480)
    }
}

// MARK: - Pestañas

private struct GeneralSettings: View {
    @AppStorage(NotchSettings.glassBottomKey) private var glassBottom = NotchSettings.glassBottomDefault
    @AppStorage(NotchSettings.hapticsKey) private var haptics = NotchSettings.hapticsDefault

    var body: some View {
        Form {
            Section("Notch") {
                Toggle(isOn: $glassBottom) {
                    Text("Parte de abajo de cristal")
                    Text("Liquid Glass transparente en la parte de abajo del notch abierto. Solo en macOS 26 o más nuevo.")
                }
                Toggle(isOn: $haptics) {
                    Text("Vibración al tocar el notch")
                    Text("Un toque en el trackpad (Force Touch) cuando el cursor llega al notch o le acercas un archivo.")
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct MusicSettings: View {
    @AppStorage(NotchSettings.hiResArtworkKey) private var hiResArtwork = NotchSettings.hiResArtworkDefault
    @State private var cacheSize = ITunesArtworkLookup.cacheSize()

    var body: some View {
        Form {
            Section("Carátulas") {
                Toggle(isOn: $hiResArtwork) {
                    Text("Carátulas en alta calidad")
                    Text("Busca la carátula en iTunes (2000 × 2000) en vez de usar la de macOS (600 × 600). Le dice a Apple qué canción suena.")
                }
                LabeledContent {
                    Button("Borrar") {
                        ITunesArtworkLookup.clearCache()
                        cacheSize = ITunesArtworkLookup.cacheSize()
                    }
                    .disabled(cacheSize == 0)
                } label: {
                    Text("Caché de carátulas")
                    Text("\(ByteCountFormatter.string(fromByteCount: Int64(cacheSize), countStyle: .file)) de 200 MB. Se vuelven a bajar cuando hagan falta.")
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct CalendarSettings: View {
    @AppStorage(NotchSettings.showCalendarKey) private var showCalendar = NotchSettings.showCalendarDefault
    @AppStorage(NotchSettings.hideAllDayEventsKey) private var hideAllDayEvents = NotchSettings.hideAllDayEventsDefault

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $showCalendar) {
                    Text("Mostrar calendario")
                    Text("El área de calendario en el notch abierto.")
                }
                Toggle(isOn: $hideAllDayEvents) {
                    Text("Ocultar eventos de todo el día")
                    Text("Cumpleaños, feriados y otros eventos sin hora.")
                }
                .disabled(!showCalendar)
            }
        }
        .formStyle(.grouped)
    }
}

private struct ShelfSettings: View {
    @State private var confirmClear = false

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    Button("Vaciar", role: .destructive) { confirmClear = true }
                } label: {
                    Text("Vaciar shelf")
                    Text("Quita todo lo guardado. Los archivos originales no se borran.")
                }
            } footer: {
                Text("Arrastra un archivo, link o texto hasta el notch para guardarlo en el shelf.")
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("¿Vaciar el shelf?", isPresented: $confirmClear) {
            Button("Vaciar", role: .destructive) {
                NotificationCenter.default.post(name: NotchSettings.clearShelfNotification, object: nil)
            }
        } message: {
            Text("Los archivos originales no se borran.")
        }
    }
}

private struct LockScreenSettings: View {
    @AppStorage(NotchSettings.lockScreenPlayerKey) private var lockScreenPlayer = NotchSettings.lockScreenPlayerDefault

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $lockScreenPlayer) {
                    Text("Carátula en la pantalla bloqueada")
                    Text("Con música sonando, la carátula a pantalla completa al bloquear. Una tecla o un clic la reduce a un mini reproductor.")
                }
                LabeledContent {
                    Button("Probar") {
                        NotificationCenter.default.post(name: LockScreenWindowController.previewNotification, object: nil)
                    }
                } label: {
                    Text("Vista previa")
                    Text("Muestra la carátula sin bloquear la Mac. Esc para cerrarla.")
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct AboutSettings: View {
    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    }

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "capsule.fill")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text("Notchly")
                .font(.title2.bold())
            Text("Versión \(version)")
                .foregroundStyle(.secondary)
            Text("Your notch was dead space. Now it plays music.")
                .font(.callout)
                .foregroundStyle(.secondary)
            Link("github.com/sebasreateguib/Notchly", destination: URL(string: "https://github.com/sebasreateguib/Notchly")!)
                .font(.callout)
            Text("Open source, licencia GPL-3.0. Usa código de boring.notch y mediaremote-adapter.")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
        }
        .padding(30)
        .frame(maxWidth: .infinity)
    }
}
