import AVFoundation
import AppKit
import SwiftUI

/// Video mudo en loop que llena su espacio (carátula animada). Empieza invisible y se funde cuando
/// el primer cuadro está listo, así lo que hay debajo (la carátula estática) nunca parpadea en negro.
struct LoopingVideoView: NSViewRepresentable {
    let url: URL
    let isPlaying: Bool

    func makeNSView(context: Context) -> LoopingVideoNSView {
        LoopingVideoNSView(url: url)
    }

    func updateNSView(_ view: LoopingVideoNSView, context: Context) {
        view.setPlaying(isPlaying)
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
        layer?.addSublayer(playerLayer)

        readyObservation = playerLayer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] layer, _ in
            guard layer.isReadyForDisplay else { return }
            Task { @MainActor in self?.revealVideo() }
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playerLayer.frame = bounds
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
    }
}
