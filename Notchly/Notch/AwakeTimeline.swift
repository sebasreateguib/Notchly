import SwiftUI

/// ¿Está apagada la pantalla? Lo actualiza `ScreenLockMonitor`; lo miran las animaciones sin fin para no
/// gastar cuando nadie las ve.
@MainActor
@Observable
final class ScreenSleep {
    static let shared = ScreenSleep()

    private(set) var isAsleep = false

    func update(_ asleep: Bool) {
        guard asleep != isAsleep else { return }
        isAsleep = asleep
    }
}

/// Un `TimelineView(.animation)` que se detiene con la pantalla apagada. Para las animaciones que no
/// terminan nunca. Como dependen de la hora, al encenderla siguen donde les toca: el salto no se ve.
struct AwakeTimeline<Content: View>: View {
    var minimumInterval: TimeInterval?
    var paused = false
    @ViewBuilder let content: (Date) -> Content

    var body: some View {
        TimelineView(.animation(minimumInterval: minimumInterval,
                                paused: paused || ScreenSleep.shared.isAsleep)) { context in
            content(context.date)
        }
    }
}
