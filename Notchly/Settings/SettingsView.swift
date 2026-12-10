import Combine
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
            ClotheslineSettings()
                .tabItem { Label("Clothesline", systemImage: "photo.on.rectangle.angled") }
            KeyboardSettings()
                .tabItem { Label("Keyboard", systemImage: "keyboard") }
            LockScreenSettings()
                .tabItem { Label("Lock Screen", systemImage: "lock") }
            AgentSettings()
                .tabItem { Label("Agents", systemImage: "brain") }
            AboutSettings()
                .tabItem { Label("About", systemImage: "info.circle") }
        }
        // Lo bastante ancha para el selector de seis estilos de cristal: si no cabe, empuja todo el
        // formulario y se corta por los dos lados.
        .frame(width: 580)
    }
}

// MARK: - Pestañas

private struct GeneralSettings: View {
    @AppStorage(NotchSettings.glassBottomKey) private var glassBottom = NotchSettings.glassBottomDefault
    @AppStorage(NotchSettings.hapticsKey) private var haptics = NotchSettings.hapticsDefault
    @AppStorage(NotchSettings.notchGlassKey) private var notchGlass = NotchSettings.notchGlassDefault
    @AppStorage(NotchSettings.levelHUDKey) private var levelHUD = NotchSettings.levelHUDDefault
    @AppStorage(NotchSettings.chargeHUDKey) private var chargeHUD = NotchSettings.chargeHUDDefault
    @AppStorage(NotchSettings.batteryAlertsKey) private var batteryAlerts = NotchSettings.batteryAlertsDefault
    @AppStorage(NotchSettings.capsLockHUDKey) private var capsLockHUD = NotchSettings.capsLockHUDDefault
    @AppStorage(NotchSettings.copyHUDKey) private var copyHUD = NotchSettings.copyHUDDefault
    @AppStorage(NotchSettings.pasteHUDKey) private var pasteHUD = NotchSettings.pasteHUDDefault
    @AppStorage(NotchSettings.shiftHUDKey) private var shiftHUD = NotchSettings.shiftHUDDefault
    @AppStorage(NotchSettings.downloadsKey) private var downloads = NotchSettings.downloadsDefault
    @AppStorage(NotchSettings.trackBannerKey) private var trackBanner = NotchSettings.trackBannerDefault
    @AppStorage(NotchSettings.lightModeKey) private var lightMode = NotchSettings.lightModeDefault
    @AppStorage(NotchSettings.levelClickKey) private var levelClick = NotchSettings.levelClickDefault
    @AppStorage(NotchSettings.welcomeKey) private var welcome = NotchSettings.welcomeDefault
    @State private var hasAccessibility = MediaKeyInterceptor.hasAccess
    private let recheck = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            Section("Notch") {
                Toggle(isOn: $glassBottom) {
                    Text("Glass bottom")
                    Text("Clear Liquid Glass at the bottom of the open notch. macOS 26 or later only.")
                }
                Toggle(isOn: $levelHUD) {
                    Text("Volume and brightness")
                    Text("When you change them, the notch shows the icon and the level. With Build mode off, it grows down with a bar like macOS's, also for the keyboard light.")
                }
                if levelHUD {
                    LabeledContent {
                        if hasAccessibility {
                            Label("Allowed", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        } else {
                            Button("Allow…") { requestAccessibility() }
                        }
                    } label: {
                        Text("Replace the macOS popup")
                        Text("Needs Accessibility, so Notchly can handle the volume and brightness keys itself. Without it, macOS shows its own popup too.")
                    }
                }
                Toggle(isOn: $capsLockHUD) {
                    Text("Caps Lock")
                    Text("When you turn Caps Lock on or off, the notch shows it.")
                }
                Toggle(isOn: $copyHUD) {
                    Text("Copy")
                    Text("When you copy text or an image, the notch shows \"Copied\" (with a thumbnail for images). Passwords from password managers are ignored.")
                }
                Toggle(isOn: $pasteHUD) {
                    Text("Paste")
                    Text("When you paste with ⌘V, the notch shows \"Pasted\". Needs Accessibility.")
                }
                Toggle(isOn: $shiftHUD) {
                    Text("Shift")
                    Text("When you tap Shift on its own, the notch shows it. Typing capitals doesn't count. Needs Accessibility.")
                }
                Toggle(isOn: $trackBanner) {
                    Text("Song changes")
                    Text("When a new song starts, the notch grows for a moment and shows its title and artist.")
                }
                Toggle(isOn: $chargeHUD) {
                    Text("Charging")
                    Text("When you plug in, the notch shows the battery. With Build mode on, a green line fills up to the charge.")
                }
                Toggle(isOn: $batteryAlerts) {
                    Text("Battery warnings")
                    Text("The notch warns you when the battery drops to 20% and when Low Power Mode turns on.")
                }
                Toggle(isOn: $downloads) {
                    Text("Downloads")
                    Text("With Build mode off, the notch shows the progress of what you download to your Downloads folder, and the file when it's done. macOS asks for access to that folder.")
                }
                .disabled(lightMode)
                Toggle(isOn: $welcome) {
                    Text("Welcome animation")
                    Text("A handwritten \"hello\" grows out of the notch the first time Notchly opens, before anything else shows. Turn it off and on again to see it once more.")
                }
                .onChange(of: welcome) { _, isOn in
                    if isOn { UserDefaults.standard.set(false, forKey: NotchSettings.welcomeShownKey) }
                }
                Toggle(isOn: $haptics) {
                    Text("Haptic feedback")
                    Text("A tap on the trackpad (Force Touch) when the pointer reaches the notch or you drag a file to it.")
                }
            }
            Section {
                Toggle(isOn: $lightMode) {
                    Text("Build mode")
                    Text("For when you work with agents. Lights around the notch: a line of colored light for volume, brightness, charging, Caps Lock and copy, and the agents' light effects (choose which ones in Agents).")
                }
                Toggle(isOn: $levelClick) {
                    Text("Click")
                    Text("A click each time the volume or brightness light moves.")
                }
            } footer: {
                Text("Off, the notch shows everything without lights.")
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
        .onReceive(recheck) { _ in hasAccessibility = MediaKeyInterceptor.hasAccess }
    }

    /// El aviso de macOS agrega Notchly a la lista; el interruptor lo prendes tú.
    private func requestAccessibility() {
        // La clave de `kAXTrustedCheckOptionPrompt`, que Swift 6 no deja usar directamente.
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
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

private struct ClotheslineSettings: View {
    @AppStorage(NotchSettings.clotheslineKey) private var enabled = NotchSettings.clotheslineDefault
    @AppStorage(NotchSettings.clotheslineScreenshotsKey) private var screenshots = NotchSettings.clotheslineDefault
    @AppStorage(NotchSettings.clotheslineNotesKey) private var notes = NotchSettings.clotheslineDefault
    @AppStorage(NotchSettings.clotheslineLinksKey) private var links = NotchSettings.clotheslineDefault
    @AppStorage(NotchSettings.clotheslineInboxKey) private var inbox = NotchSettings.clotheslineInboxDefault
    @AppStorage(NotchSettings.clotheslineAppearanceKey) private var appearance = NotchSettings.clotheslineAppearanceDefault
    @AppStorage(NotchSettings.clotheslineStyleKey) private var style = NotchSettings.clotheslineStyleDefault
    @State private var screenshotCount = ScreenshotInbox.screenshots().count
    @State private var textCount = ClotheslineFolders.noteFiles().count

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $enabled) {
                    Text("Clothesline")
                    Text("Your screenshots and what you copy hang on a line, newest first.")
                }
            } footer: {
                Text("Click a card to copy it, drag it into any app, or right-click for more.")
            }
            Section {
                Picker("Style", selection: $style) {
                    ForEach(ClotheslineStyle.allCases) { option in
                        Text(option.name).tag(option.rawValue)
                    }
                }
                .pickerStyle(.segmented)
            } footer: {
                Text(style == ClotheslineStyle.rope.rawValue
                     ? "A line runs across the screen just under the menu bar, with glass frames held by aluminium clips. Rest the pointer in the menu bar beside the notch (not on it) to bring it down; click the menu bar or move away to put it back. Based on Tendedero, by Alejandro Buján."
                     : "A steel wire hangs along the right edge of the screen, with framed prints held by metal clips. Push the pointer against the right edge, in the top half of the screen, to bring it out.")
            }
            .disabled(!enabled)
            Section {
                Picker("Color", selection: $appearance) {
                    ForEach(ClotheslineAppearance.allCases) { option in
                        Text(option.name).tag(option.rawValue)
                    }
                }
                .pickerStyle(.segmented)
            } footer: {
                Text("With the steel wire, Light has white frames and Dark has graphite ones. System follows macOS.")
            }
            .disabled(!enabled)
            Section("Hang on the line") {
                Toggle(isOn: $screenshots) {
                    Text("Screenshots")
                    Text("New screenshots hang on the line for a moment as soon as you take them.")
                }
                Toggle(isOn: $notes) {
                    Text("Copied text")
                    Text("Hangs as a note. Passwords and text from other devices are left out.")
                }
                Toggle(isOn: $links) {
                    Text("Copied links")
                    Text("Hangs as a card with the site and the page.")
                }
            }
            .disabled(!enabled)
            Section {
                Toggle(isOn: $inbox) {
                    Text("Keep screenshots off the Desktop")
                    Text("Screenshots are saved in Notchly's folder, without the floating thumbnail. When you turn this off or quit Notchly, macOS saves them where it did before.")
                }
                .disabled(!enabled || !screenshots)
                LabeledContent {
                    HStack {
                        Button("Show in Finder") { ScreenshotInbox.showInFinder() }
                        Button("Delete All…", role: .destructive) {
                            ClotheslineActions.confirmDeleteAllScreenshots()
                            screenshotCount = ScreenshotInbox.screenshots().count
                        }
                        .disabled(screenshotCount == 0)
                    }
                } label: {
                    Text("Screenshots folder")
                    Text(screenshotCount == 1 ? "1 screenshot." : "\(screenshotCount) screenshots.")
                }
            } header: {
                Text("Screenshots")
            }
            Section {
                LabeledContent {
                    Button("Delete All…", role: .destructive) {
                        ClotheslineActions.confirmDeleteAllCopiedTexts()
                        textCount = ClotheslineFolders.noteFiles().count
                    }
                    .disabled(textCount == 0)
                } label: {
                    Text("Saved text")
                    Text(textCount == 1 ? "1 note or link." : "\(textCount) notes and links.")
                }
            } header: {
                Text("Copied text")
            }
        }
        .formStyle(.grouped)
        .onAppear {
            screenshotCount = ScreenshotInbox.screenshots().count
            textCount = ClotheslineFolders.noteFiles().count
        }
    }
}

private struct LockScreenSettings: View {
    @AppStorage(NotchSettings.lockScreenPlayerKey) private var lockScreenPlayer = NotchSettings.lockScreenPlayerDefault
    @AppStorage(NotchSettings.lockScreenGlassKey) private var glassLook = NotchSettings.lockScreenGlassDefault
    @AppStorage(NotchSettings.lockScreenLyricsKey) private var lockScreenLyrics = NotchSettings.lockScreenLyricsDefault
    @AppStorage(NotchSettings.motionArtworkKey) private var motionArtwork = NotchSettings.motionArtworkDefault
    @AppStorage(NotchSettings.hiResArtworkKey) private var hiResArtwork = NotchSettings.hiResArtworkDefault
    @State private var motionCacheSize = MotionArtworkLookup.cacheSize()

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $lockScreenPlayer) {
                    Text("Artwork on the lock screen")
                    Text("While music is playing, shows the artwork full screen when you lock your Mac. Press a key or click to shrink it to a mini player.")
                }
                Toggle(isOn: $lockScreenLyrics) {
                    Text("Lyrics")
                    Text("Shows the synced lyrics in a column on the right, highlighting the line (and word) being sung, like Apple Music. They come from lrclib.net, which is told the title, artist, album and length of the song. Not every song has them.")
                }
                .disabled(!lockScreenPlayer)
                Toggle(isOn: $motionArtwork) {
                    Text("Animated artwork")
                    Text("Plays the looping video that Apple Music has for some albums. It is downloaded from music.apple.com, so it tells Apple what album is playing. Needs high-resolution artwork.")
                }
                .disabled(!lockScreenPlayer || !hiResArtwork)
                LabeledContent {
                    Button("Clear") {
                        MotionArtworkLookup.clearCache()
                        motionCacheSize = MotionArtworkLookup.cacheSize()
                    }
                    .disabled(motionCacheSize == 0)
                } label: {
                    Text("Animated artwork cache")
                    Text("\(ByteCountFormatter.string(fromByteCount: Int64(motionCacheSize), countStyle: .file)) of \(ByteCountFormatter.string(fromByteCount: Int64(MotionArtworkLookup.cacheLimitBytes), countStyle: .file)). Videos are downloaded again when needed.")
                }
                .onAppear { motionCacheSize = MotionArtworkLookup.cacheSize() }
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

private struct KeyboardSettings: View {
    @AppStorage(NotchSettings.keySoundsKey) private var enabled = NotchSettings.keySoundsDefault
    @AppStorage(NotchSettings.keySoundsPackKey) private var pack = NotchSettings.keySoundsPackDefault
    @AppStorage(NotchSettings.keySoundsVolumeKey) private var volume = NotchSettings.keySoundsVolumeDefault
    @State private var hasAccess = KeySoundService.hasAccess
    private let packs = KeySoundPack.available()
    private let recheck = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $enabled) {
                    Text("Mechanical keyboard sounds")
                    Text("A click for every key you press, in any app. Plays on key down and on key up, like a real switch.")
                }
                Picker("Sound pack", selection: $pack) {
                    ForEach(packs) { Text($0.name).tag($0.id) }
                }
                .disabled(!enabled)
                LabeledContent("Volume") {
                    Slider(value: $volume, in: 0...1)
                        .frame(width: 200)
                }
                .disabled(!enabled)
            } footer: {
                Text("The sound packs use the Mechvibes format. Notchly only listens to which key was pressed to play its sound. It never records or stores what you type.")
            }
            Section("Permission") {
                LabeledContent {
                    if hasAccess {
                        Label("Allowed", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        Button("Open Settings") {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                    }
                } label: {
                    Text("Input Monitoring")
                    Text("macOS needs it so Notchly can hear your keys in other apps. Turn on Notchly in Privacy & Security → Input Monitoring. It starts working right away.")
                }
            }
        }
        .formStyle(.grouped)
        .onReceive(recheck) { _ in hasAccess = KeySoundService.hasAccess }
    }
}

private struct AgentSettings: View {
    @AppStorage(NotchSettings.agentAlertDoneKey) private var alertDone = NotchSettings.agentAlertDefault
    @AppStorage(NotchSettings.agentAlertErrorKey) private var alertError = NotchSettings.agentAlertDefault
    @AppStorage(NotchSettings.agentAlertWaitingKey) private var alertWaiting = NotchSettings.agentAlertDefault
    @AppStorage(NotchSettings.agentAlertSoundKey) private var alertSound = NotchSettings.agentAlertDefault
    @AppStorage(NotchSettings.permissionsFromNotchKey) private var permissionsFromNotch = NotchSettings.permissionsFromNotchDefault
    @AppStorage(NotchSettings.questionsFromNotchKey) private var questionsFromNotch = NotchSettings.questionsFromNotchDefault
    @AppStorage(NotchSettings.claudeAccountLimitsKey) private var claudeAccountLimits = NotchSettings.claudeAccountLimitsDefault
    @AppStorage(NotchSettings.codexAccountLimitsKey) private var codexAccountLimits = NotchSettings.codexAccountLimitsDefault
    @AppStorage(NotchSettings.usageLimitAlertsKey) private var usageLimitAlerts = NotchSettings.usageLimitAlertsDefault
    @AppStorage(NotchSettings.rippleKey) private var ripple = NotchSettings.lightEffectsDefault
    @AppStorage(NotchSettings.agentIndicatorKey) private var indicator = NotchSettings.agentIndicatorDefault
    @AppStorage(NotchSettings.edgeGlowKey) private var edgeGlow = NotchSettings.lightEffectsDefault
    @AppStorage(NotchSettings.lightModeKey) private var lightMode = NotchSettings.lightModeDefault
    @State private var statuslineStatus = ClaudeStatuslineConnector.status()
    @State private var statuslineError: String?

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $alertDone) {
                    Text("When a task finishes")
                    Text("The notch stays closed and shows a check mark until you open it, with a summary of what it did. Tasks shorter than 5 seconds don't notify.")
                }
                Toggle(isOn: $alertWaiting) {
                    Text("When it asks for permission or asks you something")
                    Text("Stays open until you answer in the terminal.")
                }
                Toggle(isOn: $alertError) {
                    Text("When it fails")
                    Text("Shows a red mark until you open the notch. For example, when you hit your usage limit or the connection drops.")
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
            Section {
                Toggle(isOn: $ripple) {
                    Text("Light wave when a task finishes")
                    Text("A ring of light in the agent's color spreads from the notch across the screen. Red if the task failed.")
                }
                Toggle(isOn: $edgeGlow) {
                    Text("Glowing edge while an agent works")
                    Text("A line of light along the bottom of the menu bar and the notch. It pulses yellow when the agent needs you.")
                }
            } header: {
                Text("Light effects")
            } footer: {
                if !lightMode {
                    Text("Turn on Build mode in General to use them.")
                }
            }
            .disabled(!lightMode)
            Section("Permissions and questions") {
                Toggle(isOn: $permissionsFromNotch) {
                    Text("Answer permission requests in the notch")
                    Text("Allow or deny what Claude Code wants to do without going to the terminal. Choose Terminal to answer there instead.")
                }
                Toggle(isOn: $questionsFromNotch) {
                    Text("Answer Claude's questions in the notch")
                    Text("Pick an option or write your own answer when Claude Code asks you something. Choose Terminal to answer there instead.")
                }
            }
            Section {
                Toggle(isOn: $usageLimitAlerts) {
                    Text("Warn when a session limit runs low")
                    Text("The notch shows Claude Code or Codex at 80% and 90% of the 5-hour limit, and again when it runs out. Once per limit window.")
                }
                Toggle(isOn: $claudeAccountLimits) {
                    Text("Read Claude limits from your account")
                    Text("Shows your 5-hour and weekly limits even when you can't send messages. Uses the sign-in Claude Code already saved in your Keychain.")
                }
                .onChange(of: claudeAccountLimits) { _, _ in
                    Task { await ClaudeAccountLimits.shared.reset() }
                }
                Toggle(isOn: $codexAccountLimits) {
                    Text("Read Codex limits from your account")
                    Text("Shows what is left of your Codex plan even when you haven't used it lately. Uses the sign-in Codex already saved in ~/.codex/auth.json.")
                }
                .onChange(of: codexAccountLimits) { _, _ in
                    Task { await CodexAccountLimits.shared.reset() }
                }
                // Con la cuenta activada la statusline sobra: se esconde, salvo que siga conectada
                // (para poder desconectarla).
                if showsStatusline {
                    LabeledContent {
                        statuslineControl
                    } label: {
                        Text("Claude Code limits")
                        Text(statuslineSubtitle)
                    }
                }
                if let statuslineError {
                    Text(statuslineError)
                        .font(.callout)
                        .foregroundStyle(.red)
                }
            } header: {
                Text("Usage")
            } footer: {
                Text("The agents area shows what is left of your limits and what you did with Claude Code, Codex and Cursor. By default it only reads files that are already on your Mac and nothing is sent anywhere. Claude Code only shares its limits with its status line, so Notchly goes in front of yours (which keeps working as before) and saves just the limits; a copy of your settings.json is kept next to it. The account options are off by default: when on, Notchly reads the sign-in that Claude Code (Keychain; macOS asks first) or Codex (~/.codex/auth.json) already saved and asks Anthropic or ChatGPT (at most every 5 minutes) how much you've used. It never sends messages and never renews your token.")
            }
        }
        .formStyle(.grouped)
        .onAppear { statuslineStatus = ClaudeStatuslineConnector.status() }
    }

    @ViewBuilder
    private var statuslineControl: some View {
        switch statuslineStatus {
        case .claudeNotFound:
            Text("Claude Code not found").foregroundStyle(.secondary)
        case .unreadable:
            Text("Can't read settings.json").foregroundStyle(.secondary)
        case .notConnected:
            Button("Connect") { changeStatusline(connect: true) }
        case .connected:
            Button("Disconnect") { changeStatusline(connect: false) }
        }
    }

    private var showsStatusline: Bool {
        !claudeAccountLimits || statuslineStatus == .connected
    }

    private var statuslineSubtitle: String {
        switch statuslineStatus {
        case .connected where claudeAccountLimits:
            "Connected, but not needed while Claude limits are read from your account. You can disconnect it."
        case .connected: "Connected. Your 5-hour and weekly limits show up after Claude Code's next response."
        default: "Needed to show your 5-hour and weekly limits. Codex and Cursor don't need it."
        }
    }

    private func changeStatusline(connect: Bool) {
        statuslineError = nil
        do {
            if connect {
                guard FileManager.default.isExecutableFile(atPath: AgentHookInstaller.helperURL.path) else {
                    statuslineError = "Notchly's helper isn't installed yet. Restart Notchly and try again."
                    return
                }
                try ClaudeStatuslineConnector.connect()
            } else {
                try ClaudeStatuslineConnector.disconnect()
            }
        } catch {
            statuslineError = error.localizedDescription
        }
        statuslineStatus = ClaudeStatuslineConnector.status()
    }
}

private struct AboutSettings: View {
    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    }

    var body: some View {
        VStack(spacing: 10) {
            // El ícono de este mismo .app, no el que macOS tiene en caché: con varias copias de Notchly
            // (builds viejos) el sistema puede devolver el logo antiguo.
            Image(nsImage: Bundle.main.image(forResource: "AppIcon") ?? NSApp.applicationIconImage)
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
            Text("Open source, GPL-3.0 license. Uses code from boring.notch, mediaremote-adapter and Tendedero (MIT, © Alejandro Buján).")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
        }
        .padding(30)
        .frame(maxWidth: .infinity)
    }
}
