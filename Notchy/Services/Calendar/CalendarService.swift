import AppKit
import EventKit

/// Eventos de los próximos días, leídos con EventKit.
/// Se refresca solo cuando cambia el calendario, cuando cambia el día y al despertar la Mac.
@MainActor
@Observable
final class CalendarService {
    enum Access {
        case notDetermined
        case granted
        /// Denegado, restringido o solo escritura: hay que ir a Ajustes del Sistema.
        case denied
    }

    /// Días que muestra la rueda antes y después de hoy (los mismos que boring.notch).
    static let pastDays = 7
    static let futureDays = 14

    private(set) var access: Access
    /// Hoy a medianoche.
    private(set) var today: Date
    var selectedDate: Date
    /// Eventos de todos los días de la rueda, con los de todo el día primero y luego por hora.
    private(set) var events: [CalendarEvent] = []

    private let store = EKEventStore()
    private let calendar = Calendar.current
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    init() {
        access = Self.currentAccess()
        let today = Calendar.current.startOfDay(for: Date())
        self.today = today
        selectedDate = today
    }

    func start() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        let workspace = NSWorkspace.shared.notificationCenter
        observers = [
            (center, center.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.reload() }
            }),
            (center, center.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.reload() }
            }),
            (workspace, workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.reload() }
            }),
        ]
        reload()
    }

    func stop() {
        for (center, observer) in observers { center.removeObserver(observer) }
        observers.removeAll()
    }

    var days: [Date] {
        (-Self.pastDays...Self.futureDays).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
    }

    func isToday(_ day: Date) -> Bool { calendar.isDate(day, inSameDayAs: today) }

    func selectToday() {
        selectedDate = today
    }

    func events(on day: Date, includeAllDay: Bool) -> [CalendarEvent] {
        guard let nextDay = calendar.date(byAdding: .day, value: 1, to: day) else { return [] }
        return events.filter { $0.start < nextDay && $0.end > day && (includeAllDay || !$0.isAllDay) }
    }

    // MARK: - Acciones

    /// Pide permiso la primera vez; si ya se negó, abre Ajustes del Sistema en Privacidad › Calendarios.
    func requestAccess() {
        switch access {
        case .notDetermined:
            store.requestFullAccessToEvents { [weak self] _, _ in
                Task { @MainActor in self?.reload() }
            }
        case .denied:
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
                NSWorkspace.shared.open(url)
            }
        case .granted:
            break
        }
    }

    func open(_ event: CalendarEvent) {
        if let identifier = event.eventIdentifier?
            .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
            let url = URL(string: "ical://ekevent/\(identifier)?method=show&options=more"),
            NSWorkspace.shared.open(url) {
            return
        }
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
            NSWorkspace.shared.openApplication(at: app, configuration: .init())
        }
    }

    func join(_ event: CalendarEvent) {
        guard let url = event.meetingURL else { return }
        NSWorkspace.shared.open(url)
    }

    // MARK: - Privado

    private func reload() {
        let now = calendar.startOfDay(for: Date())
        if now != today {
            today = now
        }
        if !days.contains(selectedDate) {
            selectedDate = today
        }

        access = Self.currentAccess()
        guard access == .granted,
              let start = days.first,
              let end = days.last.flatMap({ calendar.date(byAdding: .day, value: 1, to: $0) }) else {
            events = []
            return
        }

        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        events = store.events(matching: predicate)
            .filter { !Self.isDeclined($0) }
            .map(CalendarEvent.init)
            .sorted { a, b in
                if a.isAllDay != b.isAllDay { return a.isAllDay }
                return a.start < b.start
            }
    }

    private static func isDeclined(_ event: EKEvent) -> Bool {
        event.attendees?.first(where: \.isCurrentUser)?.participantStatus == .declined
    }

    private static func currentAccess() -> Access {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .granted
        case .notDetermined: .notDetermined
        default: .denied
        }
    }
}
