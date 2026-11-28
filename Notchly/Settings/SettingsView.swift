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
                    GlassPreview(look: LockScreenGlass.Look(rawValue: notchGlass) ?? .liquid, kind: .notch)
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
                    GlassPreview(look: LockScreenGlass.Look(rawValue: glassLook) ?? .liquid, kind: .miniPlayer)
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

/// Vista previa del cristal elegido, como se ve en la app: sobre un fondo de pantalla al estilo de
/// macOS (bandas curvas, donde se nota la refracción), el notch abierto o el mini reproductor en
/// miniatura, con una canción de ejemplo. Un solo cristal en vivo: con muchos, Ajustes se pone lento.
@available(macOS 26.0, *)
private struct GlassPreview: View {
    enum Kind { case notch, miniPlayer }

    let look: LockScreenGlass.Look
    let kind: Kind

    var body: some View {
        ZStack(alignment: kind == .notch ? .top : .center) {
            wallpaper
            switch kind {
            case .notch: notch
            case .miniPlayer: miniPlayer
            }
        }
        .frame(height: 160)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .environment(\.colorScheme, .dark)
    }

    // MARK: - Fondo

    /// Azul profundo con bandas claras y curvas, como los fondos de macOS.
    private var wallpaper: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.05, green: 0.09, blue: 0.2), Color(red: 0.1, green: 0.22, blue: 0.45)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            ForEach(0..<5, id: \.self) { index in
                Capsule()
                    .fill(LinearGradient(colors: [Color(red: 0.72, green: 0.84, blue: 1).opacity(0.95),
                                                  Color(red: 0.3, green: 0.5, blue: 0.85).opacity(0.25)],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(width: 520, height: 46)
                    .rotationEffect(.degrees(-28))
                    .offset(x: CGFloat(index) * 70 - 120, y: CGFloat(index) * 26 - 40)
                    .shadow(color: .black.opacity(0.45), radius: 10, y: 6)
            }
        }
        .blur(radius: 0.6)
    }

    // MARK: - Notch

    private var notch: some View {
        let shape = NotchShape(topCornerRadius: NotchGeometry.openRadii.top, bottomCornerRadius: 22)
        return ZStack(alignment: .top) {
            LockScreenGlass(cornerRadius: 22, look: look, seesLockScreen: false)
                .id(look)  // una vista nueva por estilo: algunas variantes no se cambian en vivo
            shape.fill(LinearGradient(stops: NotchBackground.Style.fadeStops, startPoint: .top, endPoint: .bottom))
            player
                .padding(.horizontal, 22)
                .padding(.top, 26)
        }
        .frame(width: 300, height: 132)
        .clipShape(shape)
    }

    // MARK: - Mini reproductor

    private var miniPlayer: some View {
        ZStack {
            LockScreenGlass(cornerRadius: 22, look: look, seesLockScreen: false)
                .id(look)
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(.black.opacity(0.22))
                .padding(6)
                .blur(radius: 6)
            player
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
        }
        .frame(width: 250, height: 112)
    }

    // MARK: - Contenido de ejemplo

    private var player: some View {
        VStack(spacing: 9) {
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(LinearGradient(colors: [Color(red: 0.98, green: 0.55, blue: 0.4), Color(red: 0.6, green: 0.25, blue: 0.75)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Midnight City")
                        .font(.system(size: 12, weight: .bold))
                    Text("M83")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.75))
                }
                Spacer(minLength: 0)
                Image(systemName: "waveform")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.7))
            }
            HStack(spacing: 6) {
                Text("1:24")
                Capsule().fill(.white.opacity(0.28))
                    .frame(height: 4)
                    .overlay(alignment: .leading) {
                        GeometryReader { proxy in
                            Capsule().fill(.white).frame(width: proxy.size.width * 0.35)
                        }
                    }
                Text("-2:39")
            }
            .font(.system(size: 9, weight: .semibold).monospacedDigit())
            .foregroundStyle(.white.opacity(0.8))
            HStack(spacing: 26) {
                Image(systemName: "backward.fill").font(.system(size: 12, weight: .semibold))
                Image(systemName: "pause.fill").font(.system(size: 17, weight: .bold))
                Image(systemName: "forward.fill").font(.system(size: 12, weight: .semibold))
            }
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.4), radius: 1, y: 0.5)
    }
}

private struct AgentSettings: View {
    @AppStorage(NotchSettings.agentAlertDoneKey) private var alertDone = NotchSettings.agentAlertDefault
    @AppStorage(NotchSettings.agentAlertErrorKey) private var alertError = NotchSettings.agentAlertDefault
    @AppStorage(NotchSettings.agentAlertWaitingKey) private var alertWaiting = NotchSettings.agentAlertDefault
    @AppStorage(NotchSettings.agentAlertSoundKey) private var alertSound = NotchSettings.agentAlertDefault
    @AppStorage(NotchSettings.permissionsFromNotchKey) private var permissionsFromNotch = NotchSettings.permissionsFromNotchDefault
    @AppStorage(NotchSettings.rippleKey) private var ripple = NotchSettings.lightEffectsDefault
    @AppStorage(NotchSettings.agentIndicatorKey) private var indicator = NotchSettings.agentIndicatorDefault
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
            Section {
                Picker("Working indicator", selection: $indicator) {
                    ForEach(AgentActivityIndicator.Style.allCases) { style in
                        Text(style.name).tag(style.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                LabeledContent("Preview") {
                    AgentActivityIndicator(state: .thinking, color: AgentKind.claude.color, size: 18)
                        .frame(width: 28, height: 22)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(.black))
                }
            } header: {
                Text("In the notch")
            } footer: {
                Text("What the right side of the closed notch shows while an agent works.")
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
