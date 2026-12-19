import AppKit
import SwiftUI

// Adaptado de boring.notch (GPL-3.0), boringNotch/components/Music/MusicVisualizer.swift,
// de Harsh Vardhan Goswami: https://github.com/TheBoredTeam/boring.notch
//
// Barras de 2 pt redondeadas (cuatro en las alas). Cada 0.3 s cada barra elige una altura al azar (35–100 %)
// y va hacia ella; en pausa quedan quietas al 35 %. No analiza el audio.
// El color lo pone `MusicVisualizer`: las barras son una máscara sobre un degradado del color
// de la carátula, igual que en boring.notch.

/// Barras que "bailan" mientras suena música, teñidas con `color`.
struct MusicVisualizer: View {
    var isPlaying: Bool
    var color: Color
    var barCount = 4

    /// Ancho natural: 4 barras de 2 pt con 2 pt de separación.
    static let width: CGFloat = 16

    var body: some View {
        Rectangle()
            .fill(color.gradient)
            .mask { AudioSpectrumView(isPlaying: isPlaying && !ScreenSleep.shared.isAsleep, barCount: barCount) }
    }
}

private struct AudioSpectrumView: NSViewRepresentable {
    var isPlaying: Bool
    var barCount: Int

    func makeNSView(context: Context) -> AudioSpectrum {
        let view = AudioSpectrum(barCount: barCount)
        view.setPlaying(isPlaying)
        return view
    }

    func updateNSView(_ view: AudioSpectrum, context: Context) {
        view.setPlaying(isPlaying)
    }
}

private final class AudioSpectrum: NSView {
    private let barCount: Int
    private static let barWidth: CGFloat = 2
    private static let restScale: CGFloat = 0.35
    private static let step: TimeInterval = 0.3

    private var bars: [CAShapeLayer] = []
    private var scales: [CGFloat] = []
    private var timer: Timer?
    private var isPlaying = false

    init(barCount: Int) {
        self.barCount = barCount
        super.init(frame: .zero)
        wantsLayer = true
        for _ in 0..<barCount {
            let bar = CAShapeLayer()
            bar.fillColor = NSColor.white.cgColor
            bars.append(bar)
            scales.append(Self.restScale)
            layer?.addSublayer(bar)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Las barras ocupan todo el alto que le dé SwiftUI, centradas a lo ancho.
    override func layout() {
        super.layout()
        let width = Self.barWidth, spacing = Self.barWidth
        let total = CGFloat(barCount) * width + CGFloat(barCount - 1) * spacing
        let startX = (bounds.width - total) / 2
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (i, bar) in bars.enumerated() {
            let x = startX + CGFloat(i) * (width + spacing)
            bar.bounds = CGRect(x: 0, y: 0, width: width, height: bounds.height)
            bar.position = CGPoint(x: x + width / 2, y: bounds.midY)
            bar.path = CGPath(roundedRect: bar.bounds, cornerWidth: width / 2, cornerHeight: width / 2,
                              transform: nil)
            if !isPlaying { bar.transform = CATransform3DMakeScale(1, Self.restScale, 1) }
        }
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // Sin ventana no tiene sentido seguir con el timer.
        if window == nil { stopTimer() } else if isPlaying { startTimer() }
    }

    func setPlaying(_ playing: Bool) {
        guard playing != isPlaying else { return }
        isPlaying = playing
        if playing {
            startTimer()
            updateBars()
        } else {
            stopTimer()
            resetBars()
        }
    }

    private func startTimer() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: Self.step, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateBars() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func updateBars() {
        for (i, bar) in bars.enumerated() {
            let target = CGFloat.random(in: Self.restScale...1)
            let animation = CABasicAnimation(keyPath: "transform.scale.y")
            animation.fromValue = scales[i]
            animation.toValue = target
            animation.duration = Self.step
            animation.autoreverses = true
            animation.fillMode = .forwards
            animation.isRemovedOnCompletion = false
            animation.preferredFrameRateRange = CAFrameRateRange(minimum: 24, maximum: 24, preferred: 24)
            bar.add(animation, forKey: "scaleY")
            scales[i] = target
        }
    }

    private func resetBars() {
        for (i, bar) in bars.enumerated() {
            bar.removeAllAnimations()
            bar.transform = CATransform3DMakeScale(1, Self.restScale, 1)
            scales[i] = Self.restScale
        }
    }
}
