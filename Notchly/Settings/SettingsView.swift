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
                .tabItem { Label("Agents", systemImage: "sparkle") }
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
        }
        .formStyle(.grouped)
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
