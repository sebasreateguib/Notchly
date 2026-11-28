import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let music = MusicService()
    private var notchController: NotchWindowController?
    private var lockScreenController: LockScreenWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        music.start()

        let notch = NotchWindowController(music: music)
        notch.show()
        notchController = notch

        let lockScreen = LockScreenWindowController(music: music) { [weak notch] overlayVisible in
            notch?.setHidden(overlayVisible)
        }
        lockScreen.start()
        lockScreenController = lockScreen
    }

    func applicationWillTerminate(_ notification: Notification) {
        lockScreenController?.tearDown()
        notchController?.tearDown()
        music.stop()
    }
}
