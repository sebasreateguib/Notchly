import SwiftUI

/// Contenedor del notch: la forma negra animada y el contenido adentro.
/// Ocupa toda la ventana fija, pero solo la forma recibe el hover.
struct NotchContainerView: View {
    let model: NotchViewModel
    @AppStorage(NotchSettings.glassBottomKey) private var glassBottom = NotchSettings.glassBottomDefault
    @AppStorage(NotchSettings.showCalendarKey) private var showCalendar = NotchSettings.showCalendarDefault
    @AppStorage(NotchSettings.hideAllDayEventsKey) private var hideAllDayEvents = NotchSettings.hideAllDayEventsDefault

    var body: some View {
        let size = model.bodySize
        let radii = model.radii
        let openSize = NotchGeometry.openSize(notchHeight: model.notchSize.height, showsCalendar: model.showsCalendar)

        VStack(spacing: 0) {
            // Franja negra fuera de la pantalla que se superpone con el borde de arriba de la forma,
            // para que nunca se vea una línea entre el notch y el borde (ver NotchGeometry.topOverflow).
            // La parte que se mete en la forma es una copia exacta de la forma, recortada a sus primeras
            // filas: así también cubre las orejas, con su misma curva y sin agregarles esquinas.
            VStack(spacing: 0) {
                Rectangle()
                    .fill(.black)
                    .frame(height: NotchGeometry.topOverflow)
                NotchShape(topCornerRadius: radii.top, bottomCornerRadius: radii.bottom)
                    .fill(.black)
                    .frame(height: size.height)
                    .frame(height: NotchGeometry.topSeam, alignment: .top)
                    .clipped()
            }
            .frame(width: size.width + 2 * radii.top)
            .padding(.bottom, -NotchGeometry.topSeam)
            .zIndex(1)
            .allowsHitTesting(false)

            // El contenido va en overlays y no en un ZStack: un overlay nunca cambia el tamaño de la forma.
            // (En un ZStack, el reproductor abierto, aunque esté oculto, agrandaba el contenedor y
            // dejaba las alas fuera de la parte visible.)
            NotchBackground(
                shape: NotchShape(topCornerRadius: radii.top, bottomCornerRadius: radii.bottom),
                glass: glassBottom && model.state == .open
            )
            .overlay(alignment: .top) {
                // Contenido abierto con tamaño fijo: así no se reacomoda mientras la forma crece.
                openContent
                    .padding(NotchGeometry.openPadding)
                    .padding(.top, model.notchSize.height)
                    .frame(width: openSize.width, height: openSize.height, alignment: .top)
                    .opacity(model.isContentVisible ? 1 : 0)
                    .blur(radius: model.isContentVisible ? 0 : NotchAnimation.contentBlur)
                    .allowsHitTesting(model.isContentVisible)
            }
            .overlay(alignment: .top) {
                // Alas con el notch cerrado.
                MusicPeekView(music: model.music)
                    .frame(width: size.width, height: model.notchSize.height)
                    .opacity(model.isPeekContentVisible ? 1 : 0)
                    .blur(radius: model.isPeekContentVisible ? 0 : NotchAnimation.contentBlur)
                    .allowsHitTesting(false)
            }
            .frame(width: size.width + 2 * radii.top, height: size.height)
            .clipShape(NotchShape(topCornerRadius: radii.top, bottomCornerRadius: radii.bottom))
            .shadow(color: .black.opacity(model.state == .open ? 0.5 : 0), radius: 8, y: 2)
            .contentShape(NotchShape(topCornerRadius: radii.top, bottomCornerRadius: radii.bottom))
            .onHover { model.hoverChanged($0) }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onChange(of: model.music.showsLiveActivity, initial: true) { _, active in
            model.liveActivityChanged(active)
        }
        .onChange(of: showCalendar, initial: true) { _, shows in
            model.showsCalendar = shows
        }
        .onChange(of: model.state) { _, state in
            if state == .open { model.calendar.selectToday() }
        }
    }

    /// Reproductor a la izquierda y, si está activado, el calendario a la derecha con una línea en medio.
    private var openContent: some View {
        HStack(alignment: .top, spacing: 0) {
            MusicPlayerView(music: model.music)
                .frame(width: NotchGeometry.playerWidth, alignment: .top)
            if model.showsCalendar {
                Rectangle()
                    .fill(.white.opacity(0.1))
                    .frame(width: 1, height: MusicPlayerView.artworkSize - 16)
                    .padding(.top, 8)
                    .padding(.horizontal, NotchGeometry.columnGap)
                CalendarView(calendar: model.calendar, showsAllDayEvents: !hideAllDayEvents)
            }
        }
    }
}
