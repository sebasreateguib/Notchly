import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI

/// Lo que llena los lados de la carátula a pantalla completa, como en Droppy: la carátula sigue en espejo
/// a izquierda y derecha, cada vez más borrosa hacia afuera. El reflejo empieza con los mismos píxeles
/// donde ella termina, así que no se ve dónde está el borde del cuadrado.
///
/// La imagen mide tres carátulas de ancho (espejo, carátula, espejo) por una de alto, y va centrada detrás
/// de la nítida, que se funde con ella en la orilla (`blend`). Es chica a propósito: está borrosa, y así
/// también se puede rehacer en cada cuadro del video.
enum ArtworkSides {
    /// Alto en píxeles (y el lado de la carátula con que se hace).
    static let height = 360
    /// Parte de la carátula nítida, en cada lado, que se funde con la de atrás.
    static let blend: CGFloat = 0.07
    /// El blur más fuerte, como parte del alto, y a qué distancia del borde llega a él.
    private static let maxBlur: CGFloat = 0.05
    private static let rampLength: CGFloat = 0.3

    /// Core Image permite usar el mismo contexto desde varios hilos.
    private static let context = CIContext(options: [.cacheIntermediates: false, .highQualityDownsample: true])

    /// El fundido de las orillas de la carátula nítida. `leading` y `trailing`: cuánto se ve cada una (1, sin fundir).
    static func blendStops(leading: CGFloat, trailing: CGFloat) -> [(alpha: CGFloat, location: CGFloat)] {
        let curve: [(CGFloat, CGFloat)] = [(0, 0), (0.25, 0.16), (0.5, 0.5), (0.75, 0.84), (1, 1)]
        let start = curve.map { (alpha: leading + (1 - leading) * $0.1, location: $0.0 * blend) }
        let end = curve.reversed().map { (alpha: trailing + (1 - trailing) * $0.1, location: 1 - $0.0 * blend) }
        return start + end
    }

    private static let colorSpace = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()

    static func image(from artwork: CGImage) -> CGImage? {
        guard let output = output(from: CIImage(cgImage: artwork)) else { return nil }
        return context.createCGImage(output, from: output.extent, format: .RGBA8, colorSpace: colorSpace)
    }

    /// Para el video: dibuja en una superficie de la GPU, que la capa muestra tal cual. Con un CGImage, la
    /// CPU tendría que convertir el color de cada cuadro.
    static func surface(from frame: CVPixelBuffer, pool: CVPixelBufferPool) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
        guard let buffer, let output = output(from: CIImage(cvPixelBuffer: frame)) else { return nil }
        CVBufferSetAttachment(buffer, kCVImageBufferCGColorSpaceKey, colorSpace, .shouldPropagate)
        let origin = output.extent.origin
        context.render(output.transformed(by: CGAffineTransform(translationX: -origin.x, y: -origin.y)), to: buffer,
                       bounds: CGRect(origin: .zero, size: output.extent.size), colorSpace: colorSpace)
        return buffer
    }

    static func makePool() -> CVPixelBufferPool? {
        var pool: CVPixelBufferPool?
        CVPixelBufferPoolCreate(nil, nil, [
            kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey: 3 * height,
            kCVPixelBufferHeightKey: height,
            kCVPixelBufferMetalCompatibilityKey: true,
            kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary,
        ] as CFDictionary, &pool)
        return pool
    }

    private static func output(from source: CIImage) -> CIImage? {
        let side = CGFloat(height)
        let extent = source.extent
        guard extent.width > 0, extent.height > 0 else { return nil }
        // Cuadrada, recortada al centro si hiciera falta (como la nítida).
        let scale = max(side / extent.width, side / extent.height)
        let square = CGRect(x: 0, y: 0, width: side, height: side)
        let art = source
            // Sin orillas medio transparentes al achicarla: se verían como una línea en la unión.
            .clampedToExtent()
            .transformed(by: CGAffineTransform(translationX: -extent.midX, y: -extent.midY))
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            .transformed(by: CGAffineTransform(translationX: side / 2, y: side / 2))
            .cropped(to: square)
        let left = art.transformed(by: CGAffineTransform(scaleX: -1, y: 1))
        let right = left.transformed(by: CGAffineTransform(translationX: 2 * side, y: 0))
        let canvas = CGRect(x: -side, y: 0, width: 3 * side, height: side)

        let blur = CIFilter.maskedVariableBlur()
        // Sin esto, las orillas de arriba y abajo se mezclarían con transparente.
        blur.inputImage = art.composited(over: left).composited(over: right).clampedToExtent()
        blur.mask = mask
        blur.radius = Float(maxBlur * side)
        return blur.outputImage?.cropped(to: canvas)
    }

    /// Cuánto blur lleva cada punto: nada en el centro, y crece desde donde empieza el fundido hacia afuera.
    private static let mask: CIImage = {
        let side = CGFloat(height)
        func ramp(from start: CGFloat, to end: CGFloat) -> CIImage {
            let gradient = CIFilter.smoothLinearGradient()
            gradient.point0 = CGPoint(x: start, y: 0)
            gradient.point1 = CGPoint(x: end, y: 0)
            gradient.color0 = .black
            gradient.color1 = .white
            return gradient.outputImage ?? CIImage(color: .white)
        }
        let left = ramp(from: blend * side, to: -rampLength * side)
        let right = ramp(from: (1 - blend) * side, to: (1 + rampLength) * side)
        let both = CIFilter.maximumCompositing()
        both.inputImage = left
        both.backgroundImage = right
        return both.outputImage ?? left
    }()
}

/// Los lados de la carátula estática. `frame` es el de la carátula nítida; esto se sale por los dos lados.
struct ArtworkSidesView: View {
    let artwork: NSImage
    let frame: CGRect
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            if let image {
                Image(decorative: image, scale: 1)
                    .interpolation(.high)
                    .resizable()
                    .frame(width: frame.width * 3, height: frame.height)
                    .position(x: frame.midX, y: frame.midY)
                    .transition(.opacity)
            }
        }
        .task(id: ObjectIdentifier(artwork)) {
            guard let source = artwork.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
            let made = await Task.detached(priority: .userInitiated) { ArtworkSides.image(from: source) }.value
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) { image = made }
        }
    }
}
