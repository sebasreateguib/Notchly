import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let music = MusicService()
    private let calendar = CalendarService()
    private var notchController: NotchWindowController?
    private var lockScreenController: LockScreenWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        music.start()
        calendar.start()

        let notch = NotchWindowController(music: music, calendar: calendar)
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
        calendar.stop()
    }
}
