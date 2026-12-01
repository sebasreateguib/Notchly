import SwiftUI

/// El área de calendario del notch abierto, como la referencia del usuario: a la izquierda el día
/// elegido con sus eventos y recordatorios, y a la derecha el mes.
/// Deslizar de lado sobre el mes cambia de mes; en el resto cambia de área (ver TabSwipeDetector).
struct CalendarView: View {
    let calendar: CalendarService
    let showsAllDayEvents: Bool
    /// Dónde quedó el mes (coordenadas de la ventana): ahí deslizar de lado cambia de mes y no de
    /// pestaña (ver TabSwipeDetector).
    var onSwipeFrame: (CGRect) -> Void = { _ in }

    /// Lo que mide: más alto que las demás áreas, para que quepan las semanas.
    static let size = CGSize(width: 356, height: 158)
    private static let columnSpacing: CGFloat = 17
    private static var columnWidth: CGFloat { (size.width - columnSpacing) / 2 }

    var body: some View {
        HStack(alignment: .top, spacing: Self.columnSpacing) {
            DayColumn(calendar: calendar, showsAllDayEvents: showsAllDayEvents)
                .frame(width: Self.columnWidth, height: Self.size.height)
            MonthColumn(calendar: calendar)
                .frame(width: Self.columnWidth, height: Self.size.height)
                .background {
                    GeometryReader { proxy in
                        let frame = proxy.frame(in: .global)
                        Color.clear
                            .onAppear { onSwipeFrame(frame) }
                            .onChange(of: frame) { _, newFrame in onSwipeFrame(newFrame) }
                    }
                }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .onAppear { calendar.requestRemindersAccessIfNeeded() }
    }
}

/// El rojo del calendario de Apple.
private let accent = Color(red: 0.93, green: 0.32, blue: 0.31)

// MARK: - El día

/// «SUN 25 W44» y debajo los eventos y recordatorios de ese día.
private struct DayColumn: View {
    let calendar: CalendarService
    let showsAllDayEvents: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
                .frame(height: 16)
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    private var header: some View {
        let day = calendar.selectedDate
        return HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(day.formatted(.dateTime.weekday(.abbreviated)).uppercased())
                .font(.system(size: 11.5, weight: .bold))
                .foregroundStyle(accent)
            Text(day.formatted(.dateTime.day()))
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
            Text("W\(Calendar.current.component(.weekOfYear, from: day))")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(accent.opacity(0.55))
        }
        .contentTransition(.numericText())
        .animation(.smooth(duration: 0.2), value: day)
    }

    @ViewBuilder
    private var content: some View {
        switch calendar.access {
        case .granted:
            let events = calendar.events(on: calendar.selectedDate, includeAllDay: showsAllDayEvents)
            let reminders = calendar.reminders(on: calendar.selectedDate)
            if events.isEmpty, reminders.isEmpty {
                Text(calendar.isToday(calendar.selectedDate) ? "No events today" : "No events")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.45))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                list(events: events, reminders: reminders)
                    // Otro día es otra lista: empieza desde arriba.
                    .id(calendar.selectedDate)
            }
        case .notDetermined, .denied:
            accessPrompt
        }
    }

    private func list(events: [CalendarEvent], reminders: [CalendarReminder]) -> some View {
        TimelineView(.everyMinute) { context in
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 4) {
                        ForEach(events) { event in
                            EventCard(event: event, now: context.date,
                                      onOpen: { calendar.open(event) },
                                      onJoin: { calendar.join(event) })
                                .id(event.id)
                        }
                        ForEach(reminders) { reminder in
                            ReminderRow(reminder: reminder) { calendar.complete(reminder) }
                        }
                    }
                    // Para que lo último pueda subir por encima del desvanecido.
                    .padding(.bottom, 8)
                }
                .onAppear { scrollToNextEvent(events, proxy: proxy) }
            }
        }
        // Lo que no cabe se desvanece abajo.
        .mask {
            VStack(spacing: 0) {
                Color.black
                LinearGradient(colors: [.black, .black.opacity(0.15)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 10)
            }
        }
    }

    /// Hoy, la lista baja sola hasta el evento en curso o el próximo.
    private func scrollToNextEvent(_ events: [CalendarEvent], proxy: ScrollViewProxy) {
        guard calendar.isToday(calendar.selectedDate),
              let next = events.first(where: { !$0.isAllDay && $0.end > Date() })
        else { return }
        withTransaction(Transaction(animation: nil)) {
            proxy.scrollTo(next.id, anchor: .top)
        }
    }

    private var accessPrompt: some View {
        VStack(spacing: 6) {
            Image(systemName: "calendar.badge.lock")
                .font(.title2)
                .foregroundStyle(.white.opacity(0.55))
            Button {
                calendar.requestAccess()
            } label: {
                Text(calendar.access == .denied ? "Open Settings" : "Allow Calendar Access")
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.white.opacity(0.14), in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Un evento: barra del color de su calendario, título y horario sobre un fondo teñido.
/// Los que ya terminaron se apagan.
private struct EventCard: View {
    let event: CalendarEvent
    let now: Date
    let onOpen: () -> Void
    let onJoin: () -> Void

    var body: some View {
        // El color del calendario, aclarado para leerse sobre negro.
        let base = NSColor(event.color)
        let text = Color(nsColor: base.blended(withFraction: 0.12, of: .white) ?? base)
        HStack(spacing: 6) {
            Capsule()
                .fill(event.color)
                .frame(width: 3)
            VStack(alignment: .leading, spacing: 0) {
                Text(event.title)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(text)
                Text(time)
                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(text.opacity(0.7))
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if event.meetingURL != nil {
                Button(action: onJoin) {
                    Image(systemName: "video.fill")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 18, height: 18)
                        .background(event.color, in: Circle())
                }
                .buttonStyle(.plain)
                .help("Join meeting")
            }
        }
        .padding(3)
        .padding(.trailing, 3)
        .frame(height: 32)
        .background(event.color.opacity(0.14), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .opacity(event.isPast(at: now) ? 0.55 : 1)
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
    }

    private var time: String {
        guard !event.isAllDay, event.start < event.end else {
            return event.isAllDay ? "All day" : event.start.formatted(date: .omitted, time: .shortened)
        }
        return (event.start..<event.end).formatted(Date.IntervalFormatStyle(date: .omitted, time: .shortened))
    }
}

/// Un recordatorio: el círculo para completarlo, el nombre y la hora.
private struct ReminderRow: View {
    let reminder: CalendarReminder
    let onComplete: () -> Void
    @State private var isChecked = false

    var body: some View {
        HStack(spacing: 6) {
            Button {
                guard !isChecked else { return }
                withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { isChecked = true }
                // Se ve marcado un momento antes de irse.
                Task {
                    try? await Task.sleep(for: .milliseconds(600))
                    onComplete()
                }
            } label: {
                ZStack {
                    Circle()
                        .strokeBorder(reminder.color, lineWidth: 2)
                    Circle()
                        .fill(reminder.color)
                        .padding(3.5)
                        .scaleEffect(isChecked ? 1 : 0.01)
                        .opacity(isChecked ? 1 : 0)
                }
                .frame(width: 15, height: 15)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Mark as completed")
            Text(reminder.title)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.white)
                .strikethrough(isChecked)
                .lineLimit(1)
            Spacer(minLength: 4)
            if reminder.hasTime {
                Text(reminder.due.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.6))
                    .fixedSize()
            }
        }
        .padding(.horizontal, 4)
        .padding(.trailing, 3)
        .frame(height: 22)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

// MARK: - El mes

/// Los botones y el nombre del mes, y debajo la cuadrícula de días.
private struct MonthColumn: View {
    let calendar: CalendarService
    /// Con el cursor encima aparecen las flechas para cambiar de mes.
    @State private var isHovering = false

    private static let headerHeight: CGFloat = 20
    private static let weekdayHeight: CGFloat = 20
    private static let maxRowHeight: CGFloat = 23

    var body: some View {
        VStack(spacing: 0) {
            header
                .frame(height: Self.headerHeight)
            weekdays
                .frame(height: Self.weekdayHeight)
                .padding(.top, 2)
            grid
                .frame(maxHeight: .infinity, alignment: .top)
        }
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
    }

    private var header: some View {
        HStack(spacing: 5) {
            HStack(spacing: 5) {
                CircleButton(symbol: "chevron.left", help: "Previous month") { calendar.stepMonth(-1) }
                CircleButton(symbol: "chevron.right", help: "Next month") { calendar.stepMonth(1) }
            }
            .opacity(isHovering ? 1 : 0)
            .animation(.smooth(duration: 0.15), value: isHovering)
            Spacer(minLength: 0)
            CircleButton(symbol: "plus", help: "New event") { calendar.newEvent() }
            CircleButton(symbol: "arrow.up.left.and.arrow.down.right", help: "Open Calendar") {
                calendar.openCalendarApp()
            }
            // Clic en el mes: vuelve a hoy.
            Button { calendar.selectToday() } label: {
                Text(calendar.selectedDate.formatted(.dateTime.month(.abbreviated)).uppercased())
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(accent)
                    .contentTransition(.numericText())
            }
            .buttonStyle(.plain)
            .help("Back to today")
            .padding(.leading, 2)
        }
        .padding(.horizontal, 1)
    }

    private var weekdays: some View {
        let system = Calendar.current
        let symbols = system.veryShortStandaloneWeekdaySymbols
        let first = system.firstWeekday - 1
        return HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { offset in
                let index = (first + offset) % 7
                Text(symbols[index].uppercased())
                    .font(.system(size: 11, weight: .bold))
                    // Domingo y sábado, apagados.
                    .foregroundStyle(.white.opacity(index == 0 || index == 6 ? 0.4 : 0.9))
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var grid: some View {
        let weeks = Self.weeks(of: calendar.selectedDate)
        return GeometryReader { proxy in
            let rowHeight = min(Self.maxRowHeight, proxy.size.height / CGFloat(max(1, weeks.count)))
            VStack(spacing: 0) {
                ForEach(weeks.indices, id: \.self) { week in
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { column in
                            Group {
                                if let day = weeks[week][column] {
                                    dayButton(day, size: min(20, rowHeight))
                                } else {
                                    Color.clear
                                }
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .frame(height: rowHeight)
                }
            }
        }
    }

    private func dayButton(_ day: Date, size: CGFloat) -> some View {
        let isToday = calendar.isToday(day)
        let isSelected = day == calendar.selectedDate
        let isWeekend = Calendar.current.isDateInWeekend(day)
        return Button { calendar.selectedDate = day } label: {
            Text(day.formatted(.dateTime.day()))
                .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white.opacity(isToday || isSelected || !isWeekend ? 0.92 : 0.4))
                .frame(width: size, height: size)
                // Hoy en rojo; otro día elegido, en gris.
                .background {
                    Circle().fill(isToday ? accent : .white.opacity(isSelected ? 0.2 : 0))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Las semanas del mes de `date`, con `nil` en las casillas de otros meses.
    private static func weeks(of date: Date) -> [[Date?]] {
        let calendar = Calendar.current
        guard let month = calendar.dateInterval(of: .month, for: date),
              let count = calendar.range(of: .day, in: .month, for: date)?.count else { return [] }
        let leading = (calendar.component(.weekday, from: month.start) - calendar.firstWeekday + 7) % 7
        var days: [Date?] = Array(repeating: nil, count: leading)
        days += (0..<count).map { calendar.date(byAdding: .day, value: $0, to: month.start) }
        days += Array(repeating: nil, count: (7 - days.count % 7) % 7)
        return stride(from: 0, to: days.count, by: 7).map { Array(days[$0..<$0 + 7]) }
    }
}

private struct CircleButton: View {
    let symbol: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 8.5, weight: .bold))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 17, height: 17)
                .background(.white.opacity(0.14), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }
}
