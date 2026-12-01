import AppKit
import EventKit
import SwiftUI

/// Eventos y recordatorios del mes que se ve, leídos con EventKit.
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

    private(set) var access: Access
    /// Hoy a medianoche.
    private(set) var today: Date
    /// El día elegido, a medianoche. Su mes es el que se ve.
    var selectedDate: Date {
        didSet {
            if !calendar.isDate(selectedDate, equalTo: oldValue, toGranularity: .month) { reload() }
        }
    }
    /// Eventos del mes, con los de todo el día primero y luego por hora.
    private(set) var events: [CalendarEvent] = []
    /// Recordatorios del mes sin completar, por hora.
    private(set) var reminders: [CalendarReminder] = []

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

    func isToday(_ day: Date) -> Bool { calendar.isDate(day, inSameDayAs: today) }

    func selectToday() {
        selectedDate = today
    }

    /// El mismo día del mes anterior (-1) o del siguiente (1).
    func stepMonth(_ offset: Int) {
        if let date = calendar.date(byAdding: .month, value: offset, to: selectedDate) { selectedDate = date }
    }

    func reminders(on day: Date) -> [CalendarReminder] {
        reminders.filter { calendar.isDate($0.due, inSameDayAs: day) }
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

    /// Abre Calendario.app.
    func openCalendarApp() {
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
            NSWorkspace.shared.openApplication(at: app, configuration: .init())
        }
    }

    /// Como el «+» de Calendario: crea un evento de una hora en el día elegido (a la próxima hora si es
    /// hoy, si no a las 9) y lo abre para que le pongas nombre. Sin permiso, solo abre la app.
    func newEvent() {
        let isToday = isToday(selectedDate)
        let hour = isToday ? min(23, calendar.component(.hour, from: Date()) + 1) : 9
        guard access == .granted, let target = store.defaultCalendarForNewEvents,
              let start = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: selectedDate)
        else { return openCalendarApp() }
        let event = EKEvent(eventStore: store)
        event.calendar = target
        event.title = "New Event"
        event.startDate = start
        event.endDate = start.addingTimeInterval(3600)
        do {
            try store.save(event, span: .thisEvent)
        } catch {
            return openCalendarApp()
        }
        open(CalendarEvent(event))
        reload()
    }

    /// La primera vez que se ve el calendario, pide también los recordatorios.
    func requestRemindersAccessIfNeeded() {
        guard access == .granted, EKEventStore.authorizationStatus(for: .reminder) == .notDetermined else { return }
        store.requestFullAccessToReminders { @Sendable [weak self] _, _ in
            Task { @MainActor in self?.reload() }
        }
    }

    func complete(_ reminder: CalendarReminder) {
        guard let item = store.calendarItem(withIdentifier: reminder.id) as? EKReminder else { return }
        item.isCompleted = true
        try? store.save(item, commit: true)
        reload()
    }

    func join(_ event: CalendarEvent) {
        guard let url = event.meetingURL else { return }
        NSWorkspace.shared.open(url)
    }

    // MARK: - Privado

    private func reload() {
        let now = calendar.startOfDay(for: Date())
        if now != today {
            // Si estabas en «hoy», sigues en hoy.
            let followsToday = selectedDate == today
            today = now
            if followsToday { selectedDate = now }
        }

        access = Self.currentAccess()
        guard let month = calendar.dateInterval(of: .month, for: selectedDate) else { return }
        reloadReminders(in: month)
        guard access == .granted else {
            events = []
            return
        }

        let predicate = store.predicateForEvents(withStart: month.start, end: month.end, calendars: nil)
        events = store.events(matching: predicate)
            .filter { !Self.isDeclined($0) }
            .map(CalendarEvent.init)
            .sorted { a, b in
                if a.isAllDay != b.isAllDay { return a.isAllDay }
                return a.start < b.start
            }
    }

    /// EventKit los entrega después y fuera del hilo principal.
    private func reloadReminders(in month: DateInterval) {
        guard EKEventStore.authorizationStatus(for: .reminder) == .fullAccess else {
            reminders = []
            return
        }
        let predicate = store.predicateForIncompleteReminders(
            withDueDateStarting: month.start, ending: month.end, calendars: nil)
        store.fetchReminders(matching: predicate) { @Sendable [weak self] found in
            let reminders = (found ?? []).compactMap(CalendarReminder.init).sorted { $0.due < $1.due }
            Task { @MainActor in
                // Si mientras tanto cambiaste de mes, estos ya no son.
                guard let self, month.contains(self.selectedDate) else { return }
                self.reminders = reminders
            }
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
