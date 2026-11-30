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
    private let keySounds = KeySoundService()

    func applicationDidFinishLaunching(_ notification: Notification) {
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

        let lockScreen = LockScreenWindowController(music: music) { [weak notch] overlayVisible in
            notch?.setHidden(overlayVisible)
        }
        lockScreen.start()
        lockScreenController = lockScreen

        let clothesline = ClotheslineWindowController()
        clothesline.start()
        clotheslineController = clothesline

        keySounds.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        keySounds.stop()
        clotheslineController?.tearDown()
        lockScreenController?.tearDown()
        notchController?.tearDown()
        music.stop()
        calendar.stop()
        agentServer?.stop()
    }
}
