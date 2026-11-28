import SwiftUI

/// Calendario con el notch abierto, a la derecha del reproductor:
/// una tira con los próximos 7 días y, debajo, los eventos del día elegido.
/// Mide lo mismo de alto que la carátula para que las dos columnas queden alineadas.
struct CalendarView: View {
    let calendar: CalendarService
    let showsAllDayEvents: Bool

    static let width: CGFloat = 190

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            dayStrip
            content
        }
        .frame(width: Self.width, height: MusicPlayerView.artworkSize, alignment: .top)
    }

    // MARK: - Tira de días

    private var dayStrip: some View {
        HStack(spacing: 0) {
            ForEach(calendar.days, id: \.self) { day in
                DayCell(
                    day: day,
                    isSelected: day == calendar.selectedDate,
                    isToday: calendar.isToday(day),
                    hasEvents: calendar.access == .granted
                        && !calendar.events(on: day, includeAllDay: showsAllDayEvents).isEmpty
                ) {
                    withAnimation(.smooth(duration: 0.2)) { calendar.selectedDate = day }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: - Contenido

    @ViewBuilder
    private var content: some View {
        switch calendar.access {
        case .granted:
            let events = calendar.events(on: calendar.selectedDate, includeAllDay: showsAllDayEvents)
            if events.isEmpty {
                placeholder(symbol: "calendar", text: emptyText)
            } else {
                eventList(events)
            }
        case .notDetermined, .denied:
            accessPrompt
        }
    }

    private func eventList(_ events: [CalendarEvent]) -> some View {
        TimelineView(.everyMinute) { context in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(events) { event in
                        EventRow(event: event, now: context.date,
                                 onOpen: { calendar.open(event) },
                                 onJoin: { calendar.join(event) })
                    }
                }
            }
            // Se desvanece abajo para que se note que hay más al hacer scroll.
            .mask {
                LinearGradient(stops: [.init(color: .black, location: 0.8), .init(color: .clear, location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
        }
        .id(calendar.selectedDate)
        .transition(.opacity)
    }

    private var emptyText: String {
        if calendar.isToday(calendar.selectedDate) { return "Nada más hoy" }
        let weekday = calendar.selectedDate.formatted(.dateTime.weekday(.wide))
        return "Nada el \(weekday)"
    }

    private var accessPrompt: some View {
        VStack(spacing: 8) {
            Image(systemName: "calendar.badge.lock")
                .font(.system(size: 18))
                .foregroundStyle(.white.opacity(0.5))
            Button {
                calendar.requestAccess()
            } label: {
                Text(calendar.access == .denied ? "Abrir Ajustes" : "Dar acceso al Calendario")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(.white.opacity(0.14), in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func placeholder(symbol: String, text: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 16))
            Text(text)
                .font(.system(size: 11, weight: .medium))
        }
        .foregroundStyle(.white.opacity(0.4))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Un día de la tira: inicial del día arriba, número en un círculo y un puntito si hay eventos.
private struct DayCell: View {
    let day: Date
    let isSelected: Bool
    let isToday: Bool
    let hasEvents: Bool
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Text(day.formatted(.dateTime.weekday(.narrow)).uppercased())
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(isToday ? Color.red : .white.opacity(0.45))
                Text(day.formatted(.dateTime.day()))
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(isSelected ? .black : .white.opacity(0.85))
                    .frame(width: 22, height: 22)
                    .background {
                        Circle().fill(isSelected ? Color.white : .white.opacity(hovering ? 0.12 : 0))
                    }
                Circle()
                    .fill(.white.opacity(0.55))
                    .frame(width: 3, height: 3)
                    .opacity(hasEvents ? 1 : 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.smooth(duration: 0.15), value: hovering)
    }
}

/// Fila de un evento: barra del color del calendario, título y horario.
/// Los que ya pasaron se apagan; el que está en curso muestra hasta qué hora va.
private struct EventRow: View {
    let event: CalendarEvent
    let now: Date
    let onOpen: () -> Void
    let onJoin: () -> Void

    @State private var hovering = false

    var body: some View {
        HStack(spacing: 7) {
            Capsule()
                .fill(event.color)
                .frame(width: 3, height: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white)
                Text(timeText)
                    .font(.system(size: 10, weight: .medium).monospacedDigit())
                    .foregroundStyle(event.isOngoing(at: now) ? event.color : .white.opacity(0.5))
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if event.meetingURL != nil {
                Button(action: onJoin) {
                    Image(systemName: "video.fill")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 22, height: 22)
                        .background(event.color.opacity(0.85), in: Circle())
                }
                .buttonStyle(.plain)
                .help("Unirse a la reunión")
            }
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(.white.opacity(hovering ? 0.08 : 0)))
        .opacity(event.isPast(at: now) ? 0.45 : 1)
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
        .onHover { hovering = $0 }
        .animation(.smooth(duration: 0.15), value: hovering)
    }

    private var timeText: String {
        if event.isAllDay { return "Todo el día" }
        let end = event.end.formatted(date: .omitted, time: .shortened)
        if event.isOngoing(at: now) { return "Ahora · hasta \(end)" }
        return "\(event.start.formatted(date: .omitted, time: .shortened)) – \(end)"
    }
}
