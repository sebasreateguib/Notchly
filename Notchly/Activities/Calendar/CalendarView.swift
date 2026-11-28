import SwiftUI

/// Calendario: el área de calendario del notch abierto.
/// Mismo diseño que boring.notch (`components/Calendar/BoringCalendar.swift`, GPL-3.0):
/// mes y año a la izquierda, una rueda de días que se desliza y se centra en el día elegido,
/// y debajo los eventos de ese día con la hora de inicio y fin a la derecha.
struct CalendarView: View {
    let calendar: CalendarService
    let showsAllDayEvents: Bool
    /// Dónde quedó la rueda de días (coordenadas de la ventana): ahí deslizar mueve los días y no
    /// cambia de pestaña.
    var onDayWheelFrame: (CGRect) -> Void = { _ in }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 8) {
                monthHeader
                DayWheel(calendar: calendar)
                    .mask { Self.edgeFade }
                    .background {
                        GeometryReader { proxy in
                            let frame = proxy.frame(in: .global)
                            Color.clear
                                .onAppear { onDayWheelFrame(frame) }
                                .onChange(of: frame) { _, newFrame in onDayWheelFrame(newFrame) }
                        }
                    }
            }
            content
        }
        .frame(maxWidth: .infinity, maxHeight: MusicPlayerView.artworkSize, alignment: .top)
    }

    private var monthHeader: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(calendar.selectedDate.formatted(.dateTime.month(.abbreviated)).capitalized)
                .font(.title3)
                .fontWeight(.semibold)
                .foregroundStyle(.white)
            Text(calendar.selectedDate.formatted(.dateTime.year()))
                .font(.title3)
                .fontWeight(.light)
                .foregroundStyle(Color(white: 0.65))
        }
        .contentTransition(.numericText())
        .animation(.smooth(duration: 0.2), value: calendar.selectedDate)
    }

    /// Los días se desvanecen en los bordes de la rueda en vez de cortarse.
    private static var edgeFade: some View {
        HStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                .frame(width: 20)
            Color.black
            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: 20)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch calendar.access {
        case .granted:
            let events = calendar.events(on: calendar.selectedDate, includeAllDay: showsAllDayEvents)
            if events.isEmpty {
                EmptyEventsView(isToday: calendar.isToday(calendar.selectedDate))
            } else {
                EventList(events: events,
                          onOpen: { calendar.open($0) },
                          onJoin: { calendar.join($0) })
            }
        case .notDetermined, .denied:
            accessPrompt
        }
    }

    private var accessPrompt: some View {
        VStack(spacing: 6) {
            Image(systemName: "calendar.badge.lock")
                .font(.title2)
                .foregroundStyle(Color(white: 0.65))
            Button {
                calendar.requestAccess()
            } label: {
                Text(calendar.access == .denied ? "Abrir Ajustes" : "Dar acceso al Calendario")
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

// MARK: - Rueda de días

/// Rueda horizontal de días: se desliza con el trackpad y se ajusta al día del centro, o se elige con clic.
private struct DayWheel: View {
    let calendar: CalendarService

    @State private var scrollPosition: Int?
    /// Distingue el scroll que hacemos nosotros (clic, volver a hoy) del que hace el usuario.
    @State private var isProgrammaticScroll = false
    @State private var haptics = false

    /// Huecos antes y después de los días, para que el primero y el último también puedan quedar al centro.
    private static let spacerCount = 2
    private static let cellWidth: CGFloat = 32

    var body: some View {
        let days = calendar.days

        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                ForEach(0..<(days.count + 2 * Self.spacerCount), id: \.self) { index in
                    let dayIndex = index - Self.spacerCount
                    if days.indices.contains(dayIndex) {
                        let day = days[dayIndex]
                        DayButton(day: day,
                                  isSelected: day == calendar.selectedDate,
                                  isToday: calendar.isToday(day)) {
                            select(day, at: index)
                        }
                        .frame(width: Self.cellWidth)
                        .id(index)
                    } else {
                        Color.clear
                            .frame(width: Self.cellWidth, height: 24)
                            .id(index)
                    }
                }
            }
            .frame(height: 50)
            .scrollTargetLayout()
        }
        .scrollPosition(id: $scrollPosition, anchor: .center)
        .scrollTargetBehavior(.viewAligned)
        .sensoryFeedback(.alignment, trigger: haptics)
        .onAppear {
            isProgrammaticScroll = true
            scrollPosition = index(of: calendar.selectedDate, in: days)
        }
        .onChange(of: scrollPosition) { _, newValue in
            if isProgrammaticScroll {
                isProgrammaticScroll = false
                return
            }
            guard let newValue, days.indices.contains(newValue - Self.spacerCount) else { return }
            let day = days[newValue - Self.spacerCount]
            if day != calendar.selectedDate {
                calendar.selectedDate = day
                haptics.toggle()
            }
        }
        // Si el día cambia desde afuera (al reabrir el notch vuelve a hoy), centra la rueda en él.
        .onChange(of: calendar.selectedDate) { _, day in
            guard let target = index(of: day, in: days), scrollPosition != target else { return }
            isProgrammaticScroll = true
            withAnimation { scrollPosition = target }
        }
    }

    private func select(_ day: Date, at index: Int) {
        calendar.selectedDate = day
        isProgrammaticScroll = true
        withAnimation { scrollPosition = index }
        haptics.toggle()
    }

    private func index(of day: Date, in days: [Date]) -> Int? {
        days.firstIndex(of: day).map { $0 + Self.spacerCount }
    }
}

/// Un día de la rueda: día de la semana arriba y el número debajo. Hoy va en un círculo de acento;
/// el día elegido lleva un fondo redondeado.
private struct DayButton: View {
    let day: Date
    let isSelected: Bool
    let isToday: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Text(day.formatted(.dateTime.weekday(.abbreviated)).capitalized)
                    .font(.caption)
                    .foregroundStyle(isSelected ? .white : Color(white: 0.65))
                ZStack {
                    Circle()
                        .fill(isToday ? Color.accentColor : .clear)
                        .frame(width: 20, height: 20)
                    Text(day.formatted(.dateTime.day()))
                        .font(.body)
                        .fontWeight(.medium)
                        .foregroundStyle(isSelected ? .white : Color(white: isToday ? 0.9 : 0.65))
                }
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 4)
            .background(isSelected ? Color.accentColor.opacity(0.25) : .clear,
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Eventos

/// Lista de eventos con separadores finos. Al cambiar de día baja sola al próximo evento.
private struct EventList: View {
    let events: [CalendarEvent]
    let onOpen: (CalendarEvent) -> Void
    let onJoin: (CalendarEvent) -> Void

    var body: some View {
        TimelineView(.everyMinute) { context in
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 0) {
                        ForEach(events) { event in
                            EventRow(event: event, now: context.date,
                                     onOpen: { onOpen(event) },
                                     onJoin: { onJoin(event) })
                                .id(event.id)
                            if event.id != events.last?.id {
                                Rectangle()
                                    .fill(.gray.opacity(0.2))
                                    .frame(height: 0.5)
                            }
                        }
                    }
                }
                .onAppear { scrollToRelevantEvent(proxy: proxy) }
                .onChange(of: events) { scrollToRelevantEvent(proxy: proxy) }
            }
        }
    }

    /// Primero el próximo evento (o el que está en curso), si no el primero de todo el día, si no el último.
    private func scrollToRelevantEvent(proxy: ScrollViewProxy) {
        let now = Date()
        let target = events.first { !$0.isAllDay && $0.end > now }
            ?? events.first { $0.isAllDay }
            ?? events.last
        guard let target else { return }
        withTransaction(Transaction(animation: nil)) {
            proxy.scrollTo(target.id, anchor: .top)
        }
    }
}

/// Barra del color del calendario, título y ubicación a la izquierda; inicio y fin a la derecha.
/// Los eventos que ya terminaron se apagan.
private struct EventRow: View {
    let event: CalendarEvent
    let now: Date
    let onOpen: () -> Void
    let onJoin: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title)
                    .font(.callout)
                    .fontWeight(.medium)
                    .foregroundStyle(.white)
                    .lineLimit(2)
                if let location = event.location {
                    Text(location)
                        .font(.caption)
                        .foregroundStyle(Color(white: 0.65))
                        .lineLimit(1)
                }
            }
            .padding(.leading, 7)
            .overlay(alignment: .leading) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(event.color)
                    .frame(width: 3)
            }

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
                .help("Unirse a la reunión")
            }

            VStack(alignment: .trailing, spacing: 4) {
                if event.isAllDay {
                    Text("Todo el día")
                        .fontWeight(.medium)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                } else {
                    Text(event.start, style: .time)
                        .foregroundStyle(.white)
                    Text(event.end, style: .time)
                        .foregroundStyle(Color(white: 0.65))
                }
            }
            .font(.caption)
            .frame(minWidth: 44, alignment: .trailing)
        }
        .padding(.vertical, 5)
        .opacity(event.isPast(at: now) ? 0.6 : 1)
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
    }
}

private struct EmptyEventsView: View {
    let isToday: Bool

    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: "calendar.badge.checkmark")
                .font(.title)
                .foregroundStyle(Color(white: 0.65))
                .padding(.bottom, 2)
            Text(isToday ? "No hay eventos hoy" : "No hay eventos")
                .font(.subheadline)
                .foregroundStyle(.white)
            Text("¡Disfruta tu tiempo libre!")
                .font(.caption)
                .foregroundStyle(Color(white: 0.65))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
