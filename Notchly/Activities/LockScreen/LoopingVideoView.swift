import AVFoundation
import AppKit
import SwiftUI

/// Video mudo en loop que llena su espacio (carátula animada). Empieza invisible y se funde cuando
/// el primer cuadro está listo, así lo que hay debajo (la carátula estática) nunca parpadea en negro.
struct LoopingVideoView: NSViewRepresentable {
    let url: URL
    let isPlaying: Bool
    /// Se redondea en la capa: `clipShape` de SwiftUI no recorta una vista de AppKit.
    var cornerRadius: CGFloat = 0
    /// Bordes difuminados (ver `SoftEdge`). También en capas: `mask` de SwiftUI no la recorta.
    var feather: CGFloat = 0
    /// Cuánto se ven la orilla izquierda y la derecha: 1 nítidas, 0 fundidas del todo con lo de atrás.
    var sideOpacity: (leading: CGFloat, trailing: CGFloat) = (1, 1)
    /// El primer cuadro ya está y el video empieza a verse.
    var onReady: () -> Void = {}

    func makeNSView(context: Context) -> LoopingVideoNSView {
        LoopingVideoNSView(url: url)
    }

    func updateNSView(_ view: LoopingVideoNSView, context: Context) {
        view.onReady = onReady
        view.setSideOpacity(leading: sideOpacity.leading, trailing: sideOpacity.trailing)
        view.setPlaying(isPlaying)
        view.setCornerRadius(cornerRadius)
        view.setFeather(feather)
    }

    static func dismantleNSView(_ view: LoopingVideoNSView, coordinator: ()) {
        view.stop()
    }
}

final class LoopingVideoNSView: NSView {
    private let player = AVQueuePlayer()
    private let playerLayer = AVPlayerLayer()
    private var looper: AVPlayerLooper?
    private var readyObservation: NSKeyValueObservation?
    private var wantsPlaying = false
    private var feather: CGFloat = 0
    /// Uno difumina los lados y el otro arriba y abajo.
    private let sideFade = CAGradientLayer()
    private let verticalFade = CAGradientLayer()
    /// Funde los lados con el fondo, como la carátula estática. Va en una capa aparte para sumarse al
    /// difuminado de la animación.
    private let blendLayer = CALayer()
    private let blendFade = CAGradientLayer()
    private var sideOpacity: (leading: CGFloat, trailing: CGFloat) = (1, 1)
    var onReady: (() -> Void)?

    init(url: URL) {
        super.init(frame: .zero)
        wantsLayer = true
        layer = CALayer()

        player.isMuted = true
        player.allowsExternalPlayback = false
        player.preventsDisplaySleepDuringVideoPlayback = false
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))

        playerLayer.player = player
        playerLayer.videoGravity = .resizeAspectFill
        playerLayer.opacity = 0
        playerLayer.cornerCurve = .continuous
        playerLayer.masksToBounds = true
        blendLayer.addSublayer(playerLayer)
        layer?.addSublayer(blendLayer)
        blendFade.startPoint = CGPoint(x: 0, y: 0.5)
        blendFade.endPoint = CGPoint(x: 1, y: 0.5)
        blendFade.locations = [0, 0.14, 0.86, 1]
        sideFade.startPoint = CGPoint(x: 0, y: 0.5)
        sideFade.endPoint = CGPoint(x: 1, y: 0.5)

        readyObservation = playerLayer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] layer, _ in
            guard layer.isReadyForDisplay else { return }
            Task { @MainActor in self?.revealVideo() }
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Solo es decorativo: los clics pasan a lo que hay debajo (y muestran el login).
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        blendLayer.frame = bounds
        blendFade.frame = bounds
        playerLayer.frame = bounds
        sideFade.frame = bounds
        verticalFade.frame = bounds
        CATransaction.commit()
    }

    func setFeather(_ amount: CGFloat) {
        guard feather != amount else { return }
        feather = amount
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let stops = SoftEdge.stops(amount)
        for fade in [sideFade, verticalFade] {
            fade.colors = stops.map { NSColor($0.color).cgColor }
            fade.locations = stops.map { NSNumber(value: Double($0.location)) }
        }
        // Sin difuminado no hay máscara: no cuesta nada mientras el video está quieto.
        playerLayer.mask = amount > 0.001 ? sideFade : nil
        layer?.mask = amount > 0.001 ? verticalFade : nil
        CATransaction.commit()
    }

    func setSideOpacity(leading: CGFloat, trailing: CGFloat) {
        guard sideOpacity != (leading, trailing) else { return }
        sideOpacity = (leading, trailing)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        blendFade.colors = [leading, 1, 1, trailing].map { NSColor.black.withAlphaComponent($0).cgColor }
        // Con las dos orillas nítidas no hace falta máscara.
        blendLayer.mask = leading < 1 || trailing < 1 ? blendFade : nil
        CATransaction.commit()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsLayout = true
    }

    func setCornerRadius(_ radius: CGFloat) {
        guard playerLayer.cornerRadius != radius else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playerLayer.cornerRadius = radius
        CATransaction.commit()
    }

    func setPlaying(_ playing: Bool) {
        guard playing != wantsPlaying else { return }
        wantsPlaying = playing
        if playing { player.play() } else { player.pause() }
    }

    func stop() {
        readyObservation = nil
        player.pause()
        looper?.disableLooping()
        player.removeAllItems()
    }

    private func revealVideo() {
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.6)
        playerLayer.opacity = 1
        CATransaction.commit()
        onReady?()
    }
}

/// Perfil de un borde difuminado: de transparente en la orilla a opaco `amount` más adentro (como parte
/// del lado), sin quiebres. Lo usan el video y la carátula estática para fundirse igual.
enum SoftEdge {
    static func stops(_ amount: CGFloat) -> [Gradient.Stop] {
        let width = min(0.5, max(0, amount))
        // Con un difuminado casi nulo la orilla va quedando opaca, en vez de saltar.
        let floor = max(0, 1 - width / 0.02)
        let ramp: [(CGFloat, CGFloat)] = [(0, 0), (0.3, 0.14), (0.7, 0.78), (1, 1)]
        let start = ramp.map { position, alpha in
            Gradient.Stop(color: .black.opacity(floor + (1 - floor) * alpha), location: position * width)
        }
        let end = start.reversed().map { Gradient.Stop(color: $0.color, location: 1 - $0.location) }
        return start + end
    }
}
