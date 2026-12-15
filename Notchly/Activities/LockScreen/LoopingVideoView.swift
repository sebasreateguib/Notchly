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
    var edgeOpacity: (leading: CGFloat, trailing: CGFloat) = (1, 1)
    /// Cuánto se ven los lados en espejo (ver `ArtworkSides`), que se salen de la vista a izquierda y derecha.
    var sidesOpacity: CGFloat = 0
    /// El primer cuadro ya está y el video empieza a verse.
    var onReady: () -> Void = {}

    func makeNSView(context: Context) -> LoopingVideoNSView {
        LoopingVideoNSView(url: url)
    }

    func updateNSView(_ view: LoopingVideoNSView, context: Context) {
        view.onReady = onReady
        view.setEdgeOpacity(leading: edgeOpacity.leading, trailing: edgeOpacity.trailing)
        view.setSidesOpacity(sidesOpacity)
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
    private var edgeOpacity: (leading: CGFloat, trailing: CGFloat) = (1, 1)
    /// Los lados en espejo, detrás del video: se rehacen con cada cuadro nuevo, en chico y fuera del hilo
    /// principal.
    private let sidesLayer = CALayer()
    private var sidesOpacity: CGFloat = 0
    private var sidesTimer: Timer?
    private var isMakingSides = false
    private let sidesPool = ArtworkSides.makePool()
    /// El cuadro a la vista: mientras esté aquí, el pool no lo vuelve a usar.
    private var shownSides: CVPixelBuffer?
    /// Una por cada copia del video que va alternando el looper.
    private var frameOutputs: [ObjectIdentifier: AVPlayerItemVideoOutput] = [:]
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
        sidesLayer.opacity = 0
        sidesLayer.contentsGravity = .resize
        sidesLayer.actions = ["contents": NSNull()]
        layer?.addSublayer(sidesLayer)
        blendLayer.addSublayer(playerLayer)
        layer?.addSublayer(blendLayer)
        blendFade.startPoint = CGPoint(x: 0, y: 0.5)
        blendFade.endPoint = CGPoint(x: 1, y: 0.5)
        blendFade.locations = ArtworkSides.blendStops(leading: 0, trailing: 0).map { NSNumber(value: Double($0.location)) }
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
        sidesLayer.frame = bounds.insetBy(dx: -bounds.width, dy: 0)
        // Tan ancho como los lados en espejo, para no recortarlos.
        verticalFade.frame = sidesLayer.frame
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

    func setEdgeOpacity(leading: CGFloat, trailing: CGFloat) {
        guard edgeOpacity != (leading, trailing) else { return }
        edgeOpacity = (leading, trailing)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        blendFade.colors = ArtworkSides.blendStops(leading: leading, trailing: trailing)
            .map { NSColor.black.withAlphaComponent($0.alpha).cgColor }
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
        updateSidesTimer()
    }

    func stop() {
        readyObservation = nil
        sidesTimer?.invalidate()
        sidesTimer = nil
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

    // MARK: - Lados en espejo

    func setSidesOpacity(_ opacity: CGFloat) {
        guard sidesOpacity != opacity else { return }
        sidesOpacity = opacity
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // Sin ningún cuadro todavía no hay qué mostrar: entran con el primero.
        if sidesLayer.contents != nil { sidesLayer.opacity = Float(opacity) }
        CATransaction.commit()
        updateSidesTimer()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateSidesTimer()
    }

    /// Solo trabaja mientras el video corre y los lados se ven.
    private func updateSidesTimer() {
        let needed = wantsPlaying && sidesOpacity > 0.001 && window != nil
        if needed, sidesTimer == nil {
            // Un Timer y no un CADisplayLink: ese se para si macOS cree que la ventana no se ve, y esta
            // vive en el Space de la pantalla bloqueada. Al doble de los cuadros del video, para no
            // saltarse ninguno; si no hay uno nuevo, no hace nada.
            let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.sidesTick() }
            }
            RunLoop.main.add(timer, forMode: .common)
            sidesTimer = timer
        } else if !needed, let sidesTimer {
            sidesTimer.invalidate()
            self.sidesTimer = nil
        }
    }

    private func sidesTick() {
        guard !isMakingSides, let sidesPool, let item = player.currentItem else { return }
        // También a las copias que siguen en la cola, para que los lados no se paren al volver a empezar.
        for queued in player.items() { _ = frameOutput(for: queued) }
        let output = frameOutput(for: item)
        let time = output.itemTime(forHostTime: CACurrentMediaTime())
        guard output.hasNewPixelBuffer(forItemTime: time),
              let buffer = output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil) else { return }
        isMakingSides = true
        let frame = SidesFrame(buffer: buffer)
        let pool = SidesPool(pool: sidesPool)
        Task { [weak self] in
            let sides = await Task.detached(priority: .userInitiated) {
                ArtworkSides.surface(from: frame.buffer, pool: pool.pool).map { SidesFrame(buffer: $0) }
            }.value
            guard let self else { return }
            self.isMakingSides = false
            if let sides { self.showSides(sides.buffer) }
        }
    }

    private func showSides(_ sides: CVPixelBuffer) {
        guard let surface = CVPixelBufferGetIOSurface(sides)?.takeUnretainedValue() else { return }
        let isFirst = sidesLayer.contents == nil
        sidesLayer.contents = surface
        shownSides = sides
        guard isFirst else { return }
        // A la par del video, que se está fundiendo.
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.6)
        sidesLayer.opacity = Float(sidesOpacity)
        CATransaction.commit()
    }

    private func frameOutput(for item: AVPlayerItem) -> AVPlayerItemVideoOutput {
        let id = ObjectIdentifier(item)
        if let output = frameOutputs[id] { return output }
        // Los cuadros salen ya achicados: los originales son de 2160 × 2160.
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: ArtworkSides.height,
            kCVPixelBufferHeightKey as String: ArtworkSides.height,
            kCVPixelBufferMetalCompatibilityKey as String: true,
        ])
        item.add(output)
        frameOutputs[id] = output
        return output
    }
}

/// Para pasar un cuadro a otro hilo y de vuelta: lo toca uno solo a la vez.
private struct SidesFrame: @unchecked Sendable {
    let buffer: CVPixelBuffer
}

/// CVPixelBufferPool se puede usar desde cualquier hilo.
private struct SidesPool: @unchecked Sendable {
    let pool: CVPixelBufferPool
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
