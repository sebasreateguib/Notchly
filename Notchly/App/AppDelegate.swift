import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let music = MusicService()
    private let calendar = CalendarService()
    private let agents = AgentSessionStore()
    private var agentServer: AgentSocketServer?
    private var notchController: NotchWindowController?
    private var lockScreenController: LockScreenWindowController?
    private var clotheslineController: ClotheslineWindowController?
    private var faceIDController: FaceIDController?
    private let keySounds = KeySoundService()
    /// Vigila el bloqueo y el reposo de la pantalla desde el arranque, para callar los sonidos (SoundSilence).
    private let soundGate = ScreenLockMonitor()

    func applicationDidFinishLaunching(_ notification: Notification) {
        soundGate.start()
        music.start()
        calendar.start()

        // Los hooks de los agentes mandan sus eventos a este socket (ver AgentSocketServer).
        let agents = self.agents
        let server = AgentSocketServer { data, reply in
            Task { @MainActor in agents.handle(data, reply: reply) }
        }
        server.start()
        agentServer = server
        AgentHookInstaller.updateHelper()

        let notch = NotchWindowController(music: music, calendar: calendar, agents: agents)
        notch.show()
        notchController = notch
        if NotchSettings.welcomeDue {
            // Solo la primera vez. El notch ya arrancó en silencio (ver `NotchViewModel.isGreeting`).
            UserDefaults.standard.set(true, forKey: NotchSettings.welcomeShownKey)
            // Un respiro para que la ventana ya esté a la vista y asentada.
            Task { @MainActor [weak notch] in
                try? await Task.sleep(for: .milliseconds(900))
                notch?.showWelcome()
            }
        }

        let lockScreen = LockScreenWindowController(music: music) { [weak notch] overlayVisible in
            notch?.setHidden(overlayVisible)
        }
        lockScreen.start()
        lockScreenController = lockScreen

        let faceID = FaceIDController(
            present: { [weak notch] presentation in notch?.showFaceID(presentation) },
            onScanStart: { [weak lockScreen] in lockScreen?.shrinkForFaceID() },
            isArtworkExpanded: { [weak lockScreen] in lockScreen?.isArtworkExpanded ?? false },
            onReadyChanged: { [weak lockScreen] ready in lockScreen?.isFaceIDReady = ready })
        lockScreen.onFaceID = { [weak faceID] in faceID?.activate() }
        faceID.start()
        faceIDController = faceID

        let clothesline = ClotheslineWindowController(space: notch.space)
        clothesline.start()
        clotheslineController = clothesline

        keySounds.start()
    }

    /// Abriste Notchly cuando ya estaba corriendo: muestra los Ajustes. Es la forma de llegar a ellos con el
    /// icono de la barra de menús oculto.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        SettingsWindowController.shared.show()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        keySounds.stop()
        clotheslineController?.tearDown()
        faceIDController?.tearDown()
        lockScreenController?.tearDown()
        notchController?.tearDown()
        music.stop()
        calendar.stop()
        agentServer?.stop()
    }
}
