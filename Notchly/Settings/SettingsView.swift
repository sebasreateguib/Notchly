import Combine
import SwiftUI
import UniformTypeIdentifiers

/// Ajustes ("Settings…" en el icono de la barra de menú): una barra lateral con las secciones y, al lado,
/// la elegida. El armazón es el de Codenotch (ver SettingsWindowController y SettingsChrome).
struct SettingsView: View {
    static let width: CGFloat = 860
    static let height: CGFloat = 600
    /// La franja de arriba, donde va el semáforo.
    static let headerHeight: CGFloat = 52
    static let sidebarCollapsedKey = "settingsSidebarCollapsed"
    private static let sidebarWidth: CGFloat = 220
    private static let miniSidebarWidth: CGFloat = 68
    private static let panel = RoundedRectangle(cornerRadius: 20, style: .continuous)

    @State private var pane: SettingsPane
    @AppStorage(SettingsView.sidebarCollapsedKey) private var isCollapsed = false
    @Namespace private var selectionSpace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let sidebarToggled: () -> Void

    init(pane: SettingsPane, sidebarToggled: @escaping () -> Void) {
        _pane = State(initialValue: pane)
        self.sidebarToggled = sidebarToggled
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            // Apiladas, para que la que sale y la que entra se crucen en el mismo lugar.
            ZStack {
                detail(pane)
                    .id(pane)
                    .transition(reduceMotion ? .opacity : .settingsBlurFade)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .animation(.easeOut(duration: reduceMotion ? 0.12 : 0.24), value: pane)
            .clipped()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(SettingsPalette.window)
        .clipShape(Self.panel)
        .overlay { Self.panel.strokeBorder(SettingsPalette.edge, lineWidth: 1) }
        // Siempre oscuro, como el notch que configura.
        .environment(\.colorScheme, .dark)
        .ignoresSafeArea()
    }

    // MARK: - Barra lateral

    private var sidebar: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: Self.headerHeight)

            if isCollapsed {
                toggleButton("Show Sidebar", size: 13)
                    .padding(.bottom, 14)
            } else {
                HStack(spacing: 10) {
                    Image(nsImage: settingsAppIcon)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 22, height: 22)
                        .accessibilityHidden(true)
                    Text(verbatim: "Notchly")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                    Spacer(minLength: 0)
                    toggleButton("Hide Sidebar", size: 12)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 16)
            }

            ScrollView {
                VStack(spacing: isCollapsed ? 6 : 2) {
                    ForEach(SettingsPane.allCases, id: \.self) { item in
                        SettingsSidebarRow(pane: item, isSelected: item == pane, selectionSpace: selectionSpace,
                                           isMini: isCollapsed) { select(item) }
                    }
                }
                .padding(.horizontal, isCollapsed ? (Self.miniSidebarWidth - 44) / 2 : 10)
            }
            .scrollIndicators(.never)

            VStack(alignment: .leading, spacing: 6) {
                SettingsQuitRow(isMini: isCollapsed)
                if !isCollapsed {
                    Text("Notchly \(appVersion)")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.32))
                        .padding(.horizontal, 10)
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 16)
        }
        .frame(width: isCollapsed ? Self.miniSidebarWidth : Self.sidebarWidth)
        .frame(maxHeight: .infinity)
        .background(SettingsPalette.sidebar)
        .overlay(alignment: .trailing) { SettingsPalette.hairline.frame(width: 1) }
    }

    private func toggleButton(_ help: LocalizedStringKey, size: CGFloat) -> some View {
        Button {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) { isCollapsed.toggle() }
            sidebarToggled()
        } label: {
            Image(systemName: "sidebar.left")
                .font(.system(size: size))
                .foregroundStyle(.white.opacity(0.55))
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(SettingsPressStyle())
        .help(help)
        .accessibilityLabel(Text(help))
        .keyboardShortcut("s", modifiers: [.control, .command])
    }

    /// La pastilla se desliza con un resorte; la sección se cruza por su cuenta.
    private func select(_ item: SettingsPane) {
        guard item != pane else { return }
        withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) { pane = item }
    }

    // MARK: - Sección

    private func detail(_ pane: SettingsPane) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text(pane.title)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.white)
                    .accessibilityAddTraits(.isHeader)
                Text(pane.subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.5))
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity, alignment: .leading)

            SettingsPalette.hairline.frame(height: 1)

            content(pane)
                // El fondo es el del panel; las secciones del formulario quedan como tarjetas.
                .scrollContentBackground(.hidden)
                .buttonStyle(SettingsButtonStyle())
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    @ViewBuilder
    private func content(_ pane: SettingsPane) -> some View {
        switch pane {
        case .general: GeneralSettings()
        case .activities: ActivitySettings()
        case .music: MusicSettings()
        case .calendar: CalendarSettings()
        case .shelf: ShelfSettings()
        case .clothesline: ClotheslineSettings()
        case .keyboard: KeyboardSettings()
        case .dictation: DictationSettings()
        case .lockScreen: LockScreenSettings()
        case .agents: AgentSettings()
        case .github: GitHubSettings()
        case .about: AboutSettings()
        }
    }
}

enum SettingsPane: CaseIterable, Hashable {
    case general, activities, music, calendar, shelf, clothesline, keyboard, dictation, lockScreen, agents, github, about

    var title: LocalizedStringKey {
        switch self {
        case .general: "General"
        case .activities: "Activities"
        case .music: "Music"
        case .calendar: "Calendar"
        case .shelf: "Shelf"
        case .clothesline: "Clothesline"
        case .keyboard: "Keyboard"
        case .dictation: "Dictation"
        case .lockScreen: "Lock Screen"
        case .agents: "Agents"
        case .github: "GitHub"
        case .about: "About"
        }
    }

    var systemImage: String {
        switch self {
        case .general: "gearshape.fill"
        case .activities: "bolt.fill"
        case .music: "music.note"
        case .calendar: "calendar"
        case .shelf: "tray.full.fill"
        case .clothesline: "photo.fill.on.rectangle.fill"
        case .keyboard: "keyboard.fill"
        case .dictation: "mic.fill"
        case .lockScreen: "lock.fill"
        case .agents: "brain.fill"
        case .github: "square.grid.3x3.fill"
        case .about: "info.circle.fill"
        }
    }

    var subtitle: LocalizedStringKey {
        switch self {
        case .general: "Customize the notch, its alerts, and LARP mode."
        case .activities: "Configure battery, screen recording, hotspot, and headphone indicators."
        case .music: "Manage artwork quality and the artwork cache."
        case .calendar: "Choose which events appear in the notch."
        case .shelf: "Manage what you keep in the notch shelf."
        case .clothesline: "Set how screenshots, notes, and links hang on the line."
        case .keyboard: "Pick a keyboard sound pack and adjust its volume."
        case .dictation: "Talk and Notchly types it for you, in any app."
        case .lockScreen: "Configure the player, lyrics, and Face ID."
        case .agents: "Connect your agents and manage their alerts, indicators, and usage."
        case .github: "Show your contributions and repositories in the notch."
        case .about: "Version, source code, and credits."
        }
    }
}

@MainActor
private var settingsAppIcon: NSImage {
    // Usar el icono de este .app: la caché de macOS puede tener el de otro build.
    Bundle.main.image(forResource: "AppIcon") ?? NSApp.applicationIconImage
}

private var appVersion: String {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
}

// MARK: - Paneles

private struct GeneralSettings: View {
    @AppStorage(NotchSettings.showMenuBarIconKey) private var showMenuBarIcon = NotchSettings.showMenuBarIconDefault
    @AppStorage(NotchSettings.glassBottomKey) private var glassBottom = NotchSettings.glassBottomDefault
    @AppStorage(NotchSettings.hapticsKey) private var haptics = NotchSettings.hapticsDefault
    @AppStorage(NotchSettings.notchGlassKey) private var notchGlass = NotchSettings.notchGlassDefault
    @AppStorage(NotchSettings.levelHUDKey) private var levelHUD = NotchSettings.levelHUDDefault
    @AppStorage(NotchSettings.chargeHUDKey) private var chargeHUD = NotchSettings.chargeHUDDefault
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
            Section("Appearance") {
                Toggle(isOn: $showMenuBarIcon) {
                    Text("Show in menu bar")
                    Text("When it's hidden, right-click the notch to open Settings or quit.")
                }
                Toggle(isOn: $glassBottom) {
                    Text("Glass bottom")
                    Text("Clear Liquid Glass at the bottom of the open notch. macOS 26 or later only.")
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
            Section("Feedback") {
                Toggle(isOn: $haptics) {
                    Text("Haptic feedback")
                    Text("A tap on the trackpad (Force Touch) when the pointer reaches the notch or you drag a file to it.")
                }
                Toggle(isOn: $welcome) {
                    Text("Welcome animation")
                    Text("A handwritten \"hello\" grows out of the notch the first time Notchly opens, before anything else shows. Turn it off and on again to see it once more.")
                }
                .onChange(of: welcome) { _, isOn in
                    if isOn { UserDefaults.standard.set(false, forKey: NotchSettings.welcomeShownKey) }
                }
            }
            Section("Notch alerts") {
                Toggle(isOn: $levelHUD) {
                    Text("Volume and brightness")
                    Text("When you change them, the notch shows the icon and the level. With LARP mode off, it grows down with a bar like macOS's, also for the keyboard light.")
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
                    Text("When you plug in, the notch shows the battery. With LARP mode on, a green line fills up to the charge.")
                }
                Toggle(isOn: $downloads) {
                    Text("Downloads")
                    Text("With LARP mode off, the notch shows the progress of what you download to your Downloads folder, and the file when it's done. macOS asks for access to that folder.")
                }
                .disabled(lightMode)
            }
            Section {
                Toggle(isOn: $lightMode) {
                    Text("LARP mode")
                    Text("Look like a 10x dev while your agents do the work. Notices, levels and agent activity are drawn with lines of light around the notch. Choose the agents' light effects in Agents.")
                }
                Toggle(isOn: $levelClick) {
                    Text("Click")
                    Text("A click each time the volume or brightness light moves.")
                }
            } header: {
                Text("Visual effects")
            } footer: {
                Text("Off, the notch shows everything without lights.")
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

private struct GitHubSettings: View {
    @AppStorage(NotchSettings.showGitHubKey) private var showGitHub = NotchSettings.showGitHubDefault
    private let github = GitHubService.shared

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $showGitHub) {
                    Text("Show GitHub")
                    Text("Your contributions of the last year and your latest repositories, in their own area of the open notch.")
                }
                LabeledContent {
                    Button(github.isLoading ? "Checking…" : "Refresh") { github.refresh() }
                        .disabled(github.isLoading)
                } label: {
                    Text("Account")
                    Text(account)
                }
                .disabled(!showGitHub)
            } footer: {
                Text("Notchly asks GitHub through the GitHub CLI (gh), with the account you're signed in to there. It never sees or stores your token, and checks at most every 15 minutes, only when you open the area.")
            }
        }
        .formStyle(.grouped)
    }

    private var account: String {
        if let login = github.contributions?.login { return "@\(login)" }
        return switch github.problem {
        case .notInstalled: "The GitHub CLI isn't installed. Get it at cli.github.com."
        case .notSignedIn: "Not signed in. Run gh auth login in Terminal."
        case .failed: "Couldn't reach GitHub."
        case nil: "Not checked yet"
        }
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
            FaceIDSettingsSection()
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
            AgentConnectionsSection()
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
                    Text("Turn on LARP mode in General to use them.")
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

/// Los agentes que hay en esta Mac, cada uno con su botón para conectarlo (ver `AgentConnector`).
private struct AgentConnectionsSection: View {
    @State private var statuses: [AgentKind: AgentConnector.Status] = [:]
    @State private var errors: [AgentKind: String] = [:]
    /// Los que se conectaron o desconectaron ahora: su fila dice qué falta hacer en el agente.
    @State private var changed: Set<AgentKind> = []

    private var installed: [AgentKind] {
        AgentConnector.supported.filter { statuses[$0, default: .notInstalled] != .notInstalled }
    }

    var body: some View {
        Section {
            ForEach(installed, id: \.self) { agent in
                HStack(spacing: 10) {
                    AgentGlyph(agent: agent, state: .idle, size: 18)
                        .frame(width: 22, height: 22)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(name(of: agent))
                        Text(errors[agent] ?? subtitle(for: agent))
                            .font(.subheadline)
                            .foregroundStyle(errors[agent] == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.red))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 12)
                    control(for: agent)
                }
            }
            if installed.isEmpty {
                Text("No agents found on this Mac. Install one, open it once, and come back.")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Your agents")
        } footer: {
            Text("Works with Claude Code, Codex, Cursor, Copilot CLI, OpenCode and OMP. Connect adds Notchly to the agent's own hooks or extensions and leaves everything else as it was; if the file already existed, a copy is kept next to it. Disconnect removes only what belongs to Notchly.")
        }
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
    }

    private func name(of agent: AgentKind) -> String {
        switch agent {
        case .claude: "Claude Code"
        case .copilot: "Copilot CLI"
        default: agent.displayName
        }
    }

    @ViewBuilder
    private func control(for agent: AgentKind) -> some View {
        switch statuses[agent, default: .notInstalled] {
        case .notConnected: Button("Connect") { change(agent, connect: true) }
        case .outdated:
            HStack {
                Button("Disconnect") { change(agent, connect: false) }
                Button("Update") { change(agent, connect: true) }
            }
        case .connected: Button("Disconnect") { change(agent, connect: false) }
        case .notInstalled, .unreadable: EmptyView()
        }
    }

    private func subtitle(for agent: AgentKind) -> String {
        switch statuses[agent, default: .notInstalled] {
        case .notInstalled: ""
        case .unreadable(let path): "Can't read ~/\(path). Check that it's valid JSON."
        case .outdated: "Connected, but something is missing or from another version. Update it."
        case .notConnected where changed.contains(agent):
            agent == .codex
                ? "Disconnected. Codex may ask you to review your other hooks again."
                : "Disconnected. Sessions that are already open may need a restart."
        case .notConnected: "Not connected."
        case .connected where agent == .codex:
            changed.contains(agent)
                ? "Almost done: run /hooks in Codex, trust Notchly's hooks and start a new session."
                : "Connected. If it doesn't show up, run /hooks in Codex and trust Notchly's hooks."
        case .connected: changed.contains(agent) ? "Connected. Start a new session to see it in the notch." : "Connected."
        }
    }

    private func change(_ agent: AgentKind, connect: Bool) {
        errors[agent] = nil
        do {
            let connector = AgentConnector()
            if connect {
                guard FileManager.default.isExecutableFile(atPath: connector.helper) else {
                    errors[agent] = "Notchly's helper isn't installed yet. Restart Notchly and try again."
                    return
                }
                try connector.connect(agent)
            } else {
                try connector.disconnect(agent)
            }
            changed.insert(agent)
        } catch {
            errors[agent] = error.localizedDescription
        }
        refresh()
    }

    private func refresh() {
        let connector = AgentConnector()
        for agent in AgentConnector.supported { statuses[agent] = connector.status(of: agent) }
    }
}

private struct AboutSettings: View {
    var body: some View {
        VStack(spacing: 10) {
            Image(nsImage: settingsAppIcon)
                .resizable()
                .frame(width: 96, height: 96)
            Text("Notchly")
                .font(.title2.bold())
            Text("Version \(appVersion)")
                .foregroundStyle(.secondary)
            Text("Your notch was dead space. Now it does a bunch of random, (maybe) useful stuff.")
                .font(.callout)
                .foregroundStyle(.secondary)
            Link("github.com/sebasreateguib/Notchly", destination: URL(string: "https://github.com/sebasreateguib/Notchly")!)
                .font(.callout)
            Text("Open source, GPL-3.0 license. Uses code from boring.notch, mediaremote-adapter, Tendedero (MIT, © Alejandro Buján) and Codenotch (MIT, © Vinz).")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
        }
        .padding(30)
        .frame(maxWidth: .infinity)
    }
}
