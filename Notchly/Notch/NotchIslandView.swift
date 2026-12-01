import SwiftUI

/// Sin light mode, lo que el notch cerrado muestra al estilo Dynamic Island: la cápsula compacta
/// (carga, batería, Caps Lock, copiado y la descarga en curso) y la tarjeta del archivo que terminó
/// de bajar. El volumen, el brillo y la luz del teclado van en NotchSystemHUDView.
enum NotchIsland: Equatable {
    case level(NotchLevel)
    case downloading(DownloadActivity)
    case downloaded(FinishedDownload)

    /// Cambia cuando cambia el tipo de contenido: ahí el viejo se desvanece y entra el nuevo. Dentro
    /// del mismo tipo, solo cambian los números y la barra.
    var key: String {
        switch self {
        case .level: "level"
        case .downloading: "downloading"
        case .downloaded: "downloaded"
        }
    }

    var isCard: Bool {
        if case .downloaded = self { return true }
        return false
    }
}

/// El contenido de la cápsula o de la tarjeta. Tiene tamaño fijo: no se reacomoda mientras la forma
/// crece o se achica.
struct NotchIslandView: View {
    let island: NotchIsland
    let notchSize: CGSize
    /// Hasta dónde va la barra de la carga, que se llena al aparecer.
    var chargeProgress: Double = 0

    var body: some View {
        switch island {
        case .level(let level):
            compact(IslandCompactView(level: level, chargeProgress: chargeProgress))
        case .downloading(let download):
            compact(IslandCompactView(download: download))
        case .downloaded(let file):
            DownloadCardView(file: file)
                .frame(width: NotchGeometry.islandCardSize(notch: notchSize).width,
                       height: NotchGeometry.islandCardHeight)
                // Debajo del notch físico.
                .padding(.top, notchSize.height - 4)
        }
    }

    private func compact(_ view: IslandCompactView) -> some View {
        view.frame(width: NotchGeometry.islandCompactWidth(notch: notchSize), height: notchSize.height)
    }
}

/// La cápsula, lo más escueta posible: un icono en el ala izquierda y, en la derecha, un anillo, una
/// palabra corta o un check. El centro queda vacío porque ahí está el notch físico.
private struct IslandCompactView: View {
    enum Trailing: Equatable {
        /// `nil`: no se sabe cuánto falta, un arco que gira.
        case ring(Double?)
        case text(String)
        case check
    }

    var symbol: String
    var image: NSImage?
    var trailing: Trailing
    var tint: Color = .white
    /// Cambia para que el icono salte (avisos).
    var bounce: String?
    @State private var bounces = 0

    var body: some View {
        HStack(spacing: 0) {
            icon
                .frame(width: 16, height: 16)
                .frame(width: NotchGeometry.islandWingWidth)
            Spacer(minLength: 0)
            indicator
                .frame(width: NotchGeometry.islandWingWidth)
        }
        .animation(.smooth(duration: 0.25), value: trailing)
        .onChange(of: bounce, initial: true) { _, bounce in
            if bounce != nil { bounces += 1 }
        }
    }

    @ViewBuilder
    private var icon: some View {
        if let image {
            ArtworkView(image: image, cornerRadius: 4)
        } else {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(tint)
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.bounce, value: bounces)
        }
    }

    @ViewBuilder
    private var indicator: some View {
        switch trailing {
        case .ring(let fraction):
            IslandRing(fraction: fraction, tint: tint)
        case .text(let text):
            Text(text)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(tint)
                .contentTransition(.interpolate)
                .fixedSize()
        case .check:
            Image(systemName: "checkmark")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tint)
        }
    }
}

extension IslandCompactView {
    init(level: NotchLevel, chargeProgress: Double) {
        let bounce = level.bouncesOnAppear ? "\(level.kind)-\(level.value)" : nil
        // La carga en verde, como la línea de luz.
        let tint: Color = level.kind == .charge ? Color(red: 0.3, green: 0.85, blue: 0.4) : level.tint
        let trailing: Trailing = switch level.kind {
        case .capsLock: .text(level.label ?? "")
        case .copiedText, .copiedImage, .pasted: .check
        // Cuál de los dos Shift.
        case .shiftKey: .text(level.isRightKey ? "R" : "L")
        case .charge: .ring(chargeProgress)
        // El volumen, el brillo y la luz del teclado no llegan aquí: van en NotchSystemHUDView.
        case .lowBattery, .lowPower, .volume, .brightness, .keyboard: .ring(level.fraction)
        }
        self.init(symbol: level.symbol, image: level.image, trailing: trailing, tint: tint, bounce: bounce)
    }

    init(download: DownloadActivity) {
        self.init(symbol: download.isComplete ? "checkmark.circle" : "arrow.down",
                  trailing: .ring(download.fraction))
    }
}

/// El avance como un anillo.
private struct IslandRing: View {
    let fraction: Double?
    let tint: Color

    private static let lineWidth: CGFloat = 2.2

    var body: some View {
        ZStack {
            Circle()
                .stroke(.white.opacity(0.2), lineWidth: Self.lineWidth)
            if let fraction {
                arc(min(1, max(0, fraction)))
                    .rotationEffect(.degrees(-90))
            } else {
                TimelineView(.animation) { context in
                    arc(0.25)
                        .rotationEffect(.degrees(context.date.timeIntervalSinceReferenceDate * 360))
                }
            }
        }
        .frame(width: 14, height: 14)
    }

    private func arc(_ length: Double) -> some View {
        Circle()
            .trim(from: 0, to: length)
            .stroke(tint, style: StrokeStyle(lineWidth: Self.lineWidth, lineCap: .round))
    }
}

/// El archivo que terminó de bajar: miniatura, nombre, tamaño y un check.
private struct DownloadCardView: View {
    let file: FinishedDownload
    /// El check entra un instante después que la tarjeta.
    @State private var checked = false

    var body: some View {
        HStack(spacing: 12) {
            thumbnail
                .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 1) {
                Text(file.name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.95))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.5))
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            ZStack {
                Circle()
                    .strokeBorder(.white, lineWidth: 1.6)
                Image(systemName: "checkmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .scaleEffect(checked ? 1 : 0.4)
                    .opacity(checked ? 1 : 0)
            }
            .frame(width: 30, height: 30)
        }
        .padding(.horizontal, 18)
        .onAppear {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.6).delay(0.3)) { checked = true }
        }
    }

    @ViewBuilder
    private var thumbnail: some View {
        if let image = file.thumbnail {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: 40, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        } else {
            Image(systemName: "doc.fill")
                .font(.system(size: 20))
                .foregroundStyle(.white.opacity(0.6))
                .frame(width: 40, height: 40)
                .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
    }

    private var detail: String {
        guard file.size > 0 else { return file.folder }
        return "\(ByteCountFormatter.string(fromByteCount: file.size, countStyle: .file)) · \(file.folder)"
    }
}
