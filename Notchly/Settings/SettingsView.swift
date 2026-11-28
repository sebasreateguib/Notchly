import SwiftUI
import UniformTypeIdentifiers

/// Ventana de ajustes (⌘, o "Ajustes…" en el icono de la barra de menú).
/// Una pestaña por función, con todo lo que se puede prender o apagar.
struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettings()
                .tabItem { Label("General", systemImage: "gearshape") }
            MusicSettings()
                .tabItem { Label("Music", systemImage: "music.note") }
            CalendarSettings()
                .tabItem { Label("Calendar", systemImage: "calendar") }
            ShelfSettings()
                .tabItem { Label("Shelf", systemImage: "tray.full") }
            LockScreenSettings()
                .tabItem { Label("Lock Screen", systemImage: "lock") }
            AgentSettings()
                .tabItem { Label("Agents", systemImage: "brain") }
            AboutSettings()
                .tabItem { Label("About", systemImage: "info.circle") }
        }
        .frame(width: 480)
    }
}

// MARK: - Pestañas

private struct GeneralSettings: View {
    @AppStorage(NotchSettings.glassBottomKey) private var glassBottom = NotchSettings.glassBottomDefault
    @AppStorage(NotchSettings.hapticsKey) private var haptics = NotchSettings.hapticsDefault
    @AppStorage(NotchSettings.notchGlassKey) private var notchGlass = NotchSettings.notchGlassDefault

    var body: some View {
        Form {
            Section("Notch") {
                Toggle(isOn: $glassBottom) {
                    Text("Glass bottom")
                    Text("Clear Liquid Glass at the bottom of the open notch. macOS 26 or later only.")
                }
                Toggle(isOn: $haptics) {
                    Text("Haptic feedback")
                    Text("A tap on the trackpad (Force Touch) when the pointer reaches the notch or you drag a file to it.")
                }
            }
            if #available(macOS 26.0, *), glassBottom {
                Section {
                    Picker("Style", selection: $notchGlass) {
                        ForEach(LockScreenGlass.Look.allCases) { look in
                            Text(look.name).tag(look.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    GlassPreview(look: LockScreenGlass.Look(rawValue: notchGlass) ?? .liquid)
                } header: {
                    Text("Notch glass")
                } footer: {
                    Text("Liquid bends what's behind it, like the original Liquid Glass. Clear is almost invisible; Smoked is the darkest.")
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
            Section("Artwork") {
                Toggle(isOn: $hiResArtwork) {
                    Text("High-resolution artwork")
                    Text("Looks up the artwork on iTunes (2000 × 2000) instead of using the one from macOS (600 × 600). This tells Apple what song is playing.")
                }
                LabeledContent {
                    Button("Clear") {
                        ITunesArtworkLookup.clearCache()
                        cacheSize = ITunesArtworkLookup.cacheSize()
                    }
                    .disabled(cacheSize == 0)
                } label: {
                    Text("Artwork cache")
                    Text("\(ByteCountFormatter.string(fromByteCount: Int64(cacheSize), countStyle: .file)) of 200 MB. Artwork is downloaded again when needed.")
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
                    Text("Show calendar")
                    Text("The calendar area in the open notch.")
                }
                Toggle(isOn: $hideAllDayEvents) {
                    Text("Hide all-day events")
                    Text("Birthdays, holidays and other events without a time.")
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
                    Button("Clear", role: .destructive) { confirmClear = true }
                } label: {
                    Text("Clear shelf")
                    Text("Removes everything in the shelf. Your original files are not deleted.")
                }
            } footer: {
                Text("Drag a file, link or text to the notch to keep it in the shelf.")
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Clear the shelf?", isPresented: $confirmClear) {
            Button("Clear", role: .destructive) {
                NotificationCenter.default.post(name: NotchSettings.clearShelfNotification, object: nil)
            }
        } message: {
            Text("Your original files are not deleted.")
        }
    }
}

private struct LockScreenSettings: View {
    @AppStorage(NotchSettings.lockScreenPlayerKey) private var lockScreenPlayer = NotchSettings.lockScreenPlayerDefault
    @AppStorage(NotchSettings.lockScreenGlassKey) private var glassLook = NotchSettings.lockScreenGlassDefault

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $lockScreenPlayer) {
                    Text("Artwork on the lock screen")
                    Text("While music is playing, shows the artwork full screen when you lock your Mac. Press a key or click to shrink it to a mini player.")
                }
                LabeledContent {
                    Button("Preview") {
                        NotificationCenter.default.post(name: LockScreenWindowController.previewNotification, object: nil)
                    }
                } label: {
                    Text("Preview")
                    Text("Shows the artwork without locking your Mac. Press Esc to close it.")
                }
            }
            if #available(macOS 26.0, *) {
                Section {
                    Picker("Style", selection: $glassLook) {
                        ForEach(LockScreenGlass.Look.allCases) { look in
                            Text(look.name).tag(look.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    GlassPreview(look: LockScreenGlass.Look(rawValue: glassLook) ?? .liquid)
                } header: {
                    Text("Mini player glass")
                } footer: {
                    Text("Liquid bends what's behind it, like the original Liquid Glass. Clear is almost invisible; Smoked is the darkest.")
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// Una sola vista previa del cristal elegido, sobre una imagen con detalle (colores fuertes, rayas
/// y letras) para ver cómo refracta. Un solo cristal en vivo: con muchos, Ajustes se pone lento.
@available(macOS 26.0, *)
private struct GlassPreview: View {
    let look: LockScreenGlass.Look

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.36, green: 0.2, blue: 0.75), Color(red: 0.95, green: 0.4, blue: 0.45),
                                    Color(red: 0.98, green: 0.7, blue: 0.3)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            HStack(spacing: 8) {
                ForEach(0..<24, id: \.self) { index in
                    Rectangle().fill(.white.opacity(index.isMultiple(of: 2) ? 0.5 : 0.08)).frame(width: 5)
                }
            }
            .rotationEffect(.degrees(20))
            Text("Now Playing")
                .font(.system(size: 30, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
            LockScreenGlass(cornerRadius: 24, look: look, seesLockScreen: false)
                .id(look)  // una vista nueva por estilo: algunas variantes no se cambian en vivo
                .padding(.horizontal, 60)
                .padding(.vertical, 26)
        }
        .frame(height: 140)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private struct AgentSettings: View {
    private let library = AgentIconLibrary.shared
    @State private var error: String?
    @AppStorage(NotchSettings.agentAlertDoneKey) private var alertDone = NotchSettings.agentAlertDefault
    @AppStorage(NotchSettings.agentAlertErrorKey) private var alertError = NotchSettings.agentAlertDefault
    @AppStorage(NotchSettings.agentAlertWaitingKey) private var alertWaiting = NotchSettings.agentAlertDefault
    @AppStorage(NotchSettings.agentAlertSoundKey) private var alertSound = NotchSettings.agentAlertDefault
    @AppStorage(NotchSettings.permissionsFromNotchKey) private var permissionsFromNotch = NotchSettings.permissionsFromNotchDefault
    @AppStorage(NotchSettings.rippleKey) private var ripple = NotchSettings.lightEffectsDefault
    @AppStorage(NotchSettings.edgeGlowKey) private var edgeGlow = NotchSettings.lightEffectsDefault

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $alertDone) {
                    Text("When a task finishes")
                    Text("With a summary of what it did. Closes after 5 seconds. Tasks shorter than 5 seconds don't notify.")
                }
                Toggle(isOn: $alertWaiting) {
                    Text("When it asks for permission or asks you something")
                    Text("Stays open until you answer in the terminal.")
                }
                Toggle(isOn: $alertError) {
                    Text("When it fails")
                    Text("For example, when you hit your usage limit or the connection drops.")
                }
                Toggle(isOn: $alertSound) {
                    Text("Sound")
                    Text("A different sound for each notification.")
                }
                .disabled(!alertDone && !alertWaiting && !alertError)
            } header: {
                Text("Open the notch")
            } footer: {
                Text("If the notch is already open, it stays on the current area and only plays the sound.")
            }
            Section("Light effects") {
                Toggle(isOn: $ripple) {
                    Text("Light wave when a task finishes")
                    Text("A ring of light in the agent's color spreads from the notch across the screen. Red if the task failed.")
                }
                Toggle(isOn: $edgeGlow) {
                    Text("Glowing edge while an agent works")
                    Text("A line of light along the bottom of the menu bar and the notch. It pulses yellow when the agent needs you.")
                }
            }
            Section("Permissions") {
                Toggle(isOn: $permissionsFromNotch) {
                    Text("Answer permission requests in the notch")
                    Text("Allow or deny what Claude Code wants to do without going to the terminal. Choose Terminal to answer there instead.")
                }
            }
            Section {
                LabeledContent {
                    HStack(spacing: 10) {
                        AgentGlyph(agent: .claude, state: .thinking, size: 24)
                            .frame(width: 32, height: 32)
                        Button("Choose…", action: pickIcon)
                        if library.icon(for: .claude) != nil {
                            Button("Remove") { library.removeIcon(for: .claude) }
                        }
                    }
                } label: {
                    Text("Claude icon")
                    Text("An SVG, PDF or PNG. Stored only on your Mac. Without one, Notchly uses its own mascot.")
                }
                if let error {
                    Text(error).foregroundStyle(.red).font(.caption)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func pickIcon() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.svg, .pdf, .png]
        panel.allowsMultipleSelection = false
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try library.setIcon(from: url, for: .claude)
            error = nil
        } catch {
            self.error = "Couldn't use that file: \(error.localizedDescription)"
        }
    }
}

private struct AboutSettings: View {
    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    }

    var body: some View {
        VStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)
            Text("Notchly")
                .font(.title2.bold())
            Text("Version \(version)")
                .foregroundStyle(.secondary)
            Text("Your notch was dead space. Now it plays music.")
                .font(.callout)
                .foregroundStyle(.secondary)
            Link("github.com/sebasreateguib/Notchly", destination: URL(string: "https://github.com/sebasreateguib/Notchly")!)
                .font(.callout)
            Text("Open source, GPL-3.0 license. Uses code from boring.notch and mediaremote-adapter.")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
        }
        .padding(30)
        .frame(maxWidth: .infinity)
    }
}
