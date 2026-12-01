import AppKit
import EventKit
import SwiftUI

/// Un evento del calendario, ya copiado de EventKit para que la UI no dependa de `EKEvent`.
struct CalendarEvent: Identifiable, Equatable, Sendable {
    /// Único también entre repeticiones de un evento recurrente.
    let id: String
    /// Para abrirlo en Calendario.app.
    let eventIdentifier: String?
    let title: String
    let start: Date
    let end: Date
    let isAllDay: Bool
    let color: Color
    let location: String?
    /// Link de Zoom, Meet, Teams… si el evento tiene uno.
    let meetingURL: URL?

    init(_ event: EKEvent) {
        id = "\(event.calendarItemIdentifier)|\(event.startDate.timeIntervalSince1970)"
        eventIdentifier = event.eventIdentifier
        title = event.title.flatMap { $0.isEmpty ? nil : $0 } ?? "Untitled"
        start = event.startDate
        end = event.endDate
        isAllDay = event.isAllDay
        color = Color(nsColor: event.calendar?.color ?? .systemBlue)
        location = event.location.flatMap { $0.isEmpty ? nil : $0 }
        meetingURL = Self.meetingURL(in: event)
    }

    func isPast(at date: Date) -> Bool { end <= date }

    // MARK: - Links de reunión

    private static let meetingHosts = [
        "zoom.us", "meet.google.com", "teams.microsoft.com", "teams.live.com", "webex.com", "facetime.apple.com",
    ]

    /// Busca un link de reunión en la URL del evento, la ubicación y las notas, en ese orden.
    private static func meetingURL(in event: EKEvent) -> URL? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return nil
        }
        let texts = [event.url?.absoluteString, event.location, event.notes].compactMap { $0 }
        for text in texts {
            for match in detector.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                guard let url = match.url, let host = url.host?.lowercased() else { continue }
                if meetingHosts.contains(where: { host == $0 || host.hasSuffix("." + $0) }) {
                    return url
                }
            }
        }
        return nil
    }
}

/// Un recordatorio con fecha, copiado de EventKit.
struct CalendarReminder: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let due: Date
    /// `false` si es para el día, sin hora.
    let hasTime: Bool
    /// El color de su lista.
    let color: Color

    init?(_ reminder: EKReminder) {
        guard let components = reminder.dueDateComponents,
              let due = Calendar.current.date(from: components) else { return nil }
        id = reminder.calendarItemIdentifier
        title = reminder.title.flatMap { $0.isEmpty ? nil : $0 } ?? "Untitled"
        self.due = due
        hasTime = components.hour != nil
        color = Color(nsColor: reminder.calendar?.color ?? .systemOrange)
    }
}
