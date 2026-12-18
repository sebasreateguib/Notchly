import AppKit
import SwiftUI

enum NotchGeometry {
    /// Tamaño del notch físico. En pantallas sin notch, una barra simulada del alto de la barra de menú.
    @MainActor
    static func notchSize(on screen: NSScreen) -> CGSize {
        let height = screen.safeAreaInsets.top > 0
            ? screen.safeAreaInsets.top
            : screen.frame.maxY - screen.visibleFrame.maxY

        if let left = screen.auxiliaryTopLeftArea?.width,
           let right = screen.auxiliaryTopRightArea?.width {
            return CGSize(width: screen.frame.width - left - right, height: height)
        }
        return CGSize(width: 185, height: max(height, 24))
    }

    /// Cuánto sobresale la ventana por encima del borde de la pantalla, con una franja negra.
    /// Evita que se vea una línea entre el borde y el notch: con Liquid Glass, la forma queda corrida
    /// ~0.5 pt hacia abajo durante ~250 ms después de abrir (medido en referencias/videos/bug-despega.mov).
    static let topOverflow: CGFloat = 4
    /// Cuánto se superpone esa franja con la forma.
    static let topSeam: CGFloat = 2

    // Tamaños medidos en un video de referencia.
    static let hoverGrowth = CGSize(width: 32, height: 4)
    /// Ancho de cada ala del `peek`. Con 30 pt (en vez de ~40) queda más compacto, como boring.notch.
    static let peekWingWidth: CGFloat = 30
    /// Más anchas mientras se muestra el volumen o el brillo: ahí van el icono y el porcentaje.
    static let levelWingWidth: CGFloat = 52
    /// Altura de la fila de «♪ Título — Artista» que cuelga bajo las alas al cambiar de canción.
    static let trackBannerHeight: CGFloat = 26
    /// Ancho extra del cuerpo mientras se ve esa fila, para que el título respire.
    static let trackBannerExtraWidth: CGFloat = 36
    /// Sin light mode, el volumen y las luces: cuánto más ancho que el notch físico y cuánto le
    /// crece hacia abajo.
    static let systemHUDExtraWidth: CGFloat = 112
    static let systemHUDHeight: CGFloat = 48
    static let systemHUDRadii = (top: CGFloat(12), bottom: CGFloat(26))
    /// Sin light mode (NotchIslandView): la cápsula compacta tiene un ala a cada lado del notch
    /// físico, con su alto; la tarjeta es algo más ancha y cuelga por debajo.
    static let islandWingWidth: CGFloat = 38
    static let islandCardExtraWidth: CGFloat = 44
    static let islandCardHeight: CGFloat = 64
    static let islandCompactRadii = (top: CGFloat(6), bottom: CGFloat(18))
    static let islandCardRadii = (top: CGFloat(12), bottom: CGFloat(32))

    static func islandCompactWidth(notch: CGSize) -> CGFloat {
        notch.width + 2 * islandWingWidth
    }

    /// La tarjeta de bienvenida (NotchWelcomeView): más ancha y alta que la de la descarga.
    static let welcomeCardWidth: CGFloat = 300
    static let welcomeCardHeight: CGFloat = 104

    static func welcomeCardSize(notch: CGSize) -> CGSize {
        CGSize(width: welcomeCardWidth, height: notch.height + welcomeCardHeight)
    }

    /// La tarjeta del límite de uso: más ancha que la de la descarga, para que quepa la frase entera.
    static let usageCardWidth: CGFloat = 340

    static func usageCardSize(notch: CGSize) -> CGSize {
        CGSize(width: max(usageCardWidth, islandCompactWidth(notch: notch) + islandCardExtraWidth),
               height: notch.height + islandCardHeight)
    }

    /// La tarjeta de batería baja o llena: cabe el título, dos líneas de detalle y la pila grande.
    static let batteryCardWidth: CGFloat = 330
    /// La cápsula de batería: «Low Battery» a la izquierda del notch y «20 % ▭» a la derecha.
    static let batteryCapsuleWingWidth: CGFloat = 112
    /// La tarjeta de Face ID, sin contar el notch: la cara y una línea debajo.
    static let faceIDCardSize = CGSize(width: 200, height: 104)

    static func islandCardSize(notch: CGSize) -> CGSize {
        CGSize(width: islandCompactWidth(notch: notch) + islandCardExtraWidth,
               height: notch.height + islandCardHeight)
    }
    /// Margen alrededor del contenido abierto.
    static let openPadding = EdgeInsets(top: 10, leading: 22, bottom: 20, trailing: 22)

    /// Música va más compacta: menos ancha y menos alta, con los iconos más cerca de la orilla para
    /// que no se metan detrás del notch físico.
    static let musicPadding = EdgeInsets(top: 4, leading: 20, bottom: 16, trailing: 20)
    static let musicTabInset: CGFloat = 12

    static let calendarPadding = EdgeInsets(top: 4, leading: 22, bottom: 16, trailing: 22)

    static func openPadding(for tab: NotchTab) -> EdgeInsets {
        switch tab {
        case .music: musicPadding
        case .calendar: calendarPadding
        case .shelf, .agents, .github: openPadding
        }
    }

    /// Margen de los iconos de las áreas respecto a la orilla.
    static func tabInset(for tab: NotchTab) -> CGFloat {
        tab == .music ? musicTabInset : openPadding.leading
    }

    static let tabIconMaxWidth: CGFloat = 30
    static let tabIconSpacing: CGFloat = 2

    /// El ancho de cada icono de un lado: 30 pt o, si no caben todos entre la orilla y el notch físico (tres en
    /// Música, que es angosta), lo que haya.
    static func tabIconWidth(count: Int, bodyWidth: CGFloat, notchWidth: CGFloat, inset: CGFloat) -> CGFloat {
        guard count > 0 else { return tabIconMaxWidth }
        let room = (bodyWidth - notchWidth) / 2 - inset - CGFloat(count - 1) * tabIconSpacing
        return min(tabIconMaxWidth, max(18, (room / CGFloat(count) * 2).rounded(.down) / 2))
    }

    /// Agentes con el detalle de un proveedor abierto (ProviderDetailView): mucho más ancho y alto, para
    /// que quepan los límites, las estadísticas, la gráfica de 30 días y los proyectos.
    static let agentsExpandedSize = CGSize(width: 520, height: 236)

    /// Una pregunta del agente (QuestionCard): ancho fijo; el alto lo mide la tarjeta, según cuántas
    /// opciones tenga, hasta `maxOpenHeight`.
    static let agentsQuestionWidth: CGFloat = 300

    /// Lo más alto que puede llegar el notch abierto (la ventana mide esto). Lo transparente deja
    /// pasar los clics, así que no estorba.
    static let maxOpenHeight: CGFloat = 480

    /// Ancho de las demás áreas.
    @MainActor
    static var playerWidth: CGFloat {
        MusicPlayerView.artworkSize + MusicPlayerView.columnSpacing + MusicPlayerView.columnWidth
    }
    /// Notch abierto: el contenido empieza debajo del notch físico. Shelf y agentes miden lo mismo;
    /// música es más chica y el calendario un poco más alto. `agentsSize`: el contenido de agentes
    /// cuando crece (el detalle de un proveedor o una pregunta).
    @MainActor
    static func openSize(notchHeight: CGFloat, tab: NotchTab, agentsSize: CGSize? = nil) -> CGSize {
        let padding = openPadding(for: tab)
        let content = switch tab {
        case .music: MusicPlayerView.size
        case .calendar: CalendarView.size
        case .agents: agentsSize ?? CGSize(width: playerWidth, height: MusicPlayerView.artworkSize)
        case .shelf: CGSize(width: playerWidth, height: MusicPlayerView.artworkSize)
        case .github: GitHubView.size
        }
        return CGSize(width: padding.leading + content.width + padding.trailing,
                      height: notchHeight + padding.top + content.height + padding.bottom)
    }

    // Radios: cerrado se funde con el notch físico, abierto es más redondo.
    static let closedRadii = (top: CGFloat(6), bottom: CGFloat(14))
    static let openRadii = (top: CGFloat(19), bottom: CGFloat(24))
    /// Música y calendario, más redondos abajo.
    static let roundRadii = (top: CGFloat(19), bottom: CGFloat(36))
}
