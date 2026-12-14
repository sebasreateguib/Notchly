@preconcurrency import AVFoundation
import Vision
import os

/// Lo que se vio en un cuadro de la cámara.
struct FaceSample: @unchecked Sendable {
    /// Cuántas caras hay. Con más de una no se reconoce a nadie: podría ser otro el que mira.
    var faceCount: Int
    /// La huella de la cara (Vision), si había una sola, de frente y lo bastante cerca.
    var print: VNFeaturePrintObservation?
    /// Qué tan abiertos están los ojos (alto entre ancho del ojo, promedio de los dos).
    var eyeOpenness: Double?
}

/// La cámara de la Mac, cuadro a cuadro, con Vision: cuántas caras hay, la huella de la cara y qué tan
/// abiertos están los ojos.
///
/// La huella es la de `VNGenerateImageFeaturePrintRequest` sobre el recorte de la cara: un vector que
/// se parece más entre fotos de la misma cara que entre caras distintas. No es el Face ID del iPhone
/// (no hay sensor de profundidad ni un modelo de identidad): Apple no da a otras apps un
/// reconocimiento facial seguro.
final class FaceScanner: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    enum ScanError: Error { case noCamera, denied, failed }

    /// Se llama en el hilo principal con cada cuadro analizado (unos 10 por segundo).
    var onSample: (@MainActor (FaceSample) -> Void)?

    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "com.notchly.faceid.camera", qos: .userInitiated)
    private var isConfigured = false
    private var lastAnalysis = Date.distantPast
    private let log = Logger(subsystem: "com.notchly.Notchly", category: "FaceID")

    static var hasCameraAccess: Bool { AVCaptureDevice.authorizationStatus(for: .video) == .authorized }

    static func requestCameraAccess() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .video)
        default: return false
        }
    }

    /// La cámara de la Mac antes que la del iPhone (Continuity Camera) u otras.
    private static func camera() -> AVCaptureDevice? {
        let builtIn = AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera], mediaType: .video,
                                                       position: .unspecified).devices.first
        return builtIn ?? AVCaptureDevice.default(for: .video)
    }

    func start() throws {
        guard Self.hasCameraAccess else { throw ScanError.denied }
        guard let device = Self.camera() else { throw ScanError.noCamera }
        if !isConfigured {
            session.beginConfiguration()
            session.sessionPreset = .high
            guard let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) else {
                session.commitConfiguration()
                throw ScanError.failed
            }
            session.addInput(input)
            let output = AVCaptureVideoDataOutput()
            output.alwaysDiscardsLateVideoFrames = true
            output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)]
            output.setSampleBufferDelegate(self, queue: queue)
            guard session.canAddOutput(output) else {
                session.commitConfiguration()
                throw ScanError.failed
            }
            session.addOutput(output)
            session.commitConfiguration()
            isConfigured = true
        }
        queue.async { [self] in if !session.isRunning { session.startRunning() } }
    }

    func stop() {
        queue.async { [self] in if session.isRunning { session.stopRunning() } }
    }

    /// La sesión de captura, para mostrar la cámara en Ajustes al registrar tu cara.
    var captureSession: AVCaptureSession { session }

    // MARK: - Cuadros

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        // Unos 10 cuadros por segundo bastan, y así la cámara no calienta la Mac.
        let now = Date()
        guard now.timeIntervalSince(lastAnalysis) >= 0.1,
              let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastAnalysis = now
        let sample = Self.analyze(pixels)
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.onSample?(sample) }
        }
    }

    private static func analyze(_ pixels: CVPixelBuffer) -> FaceSample {
        let handler = VNImageRequestHandler(cvPixelBuffer: pixels, orientation: .up)
        let landmarks = VNDetectFaceLandmarksRequest()
        guard (try? handler.perform([landmarks])) != nil, let faces = landmarks.results else {
            return FaceSample(faceCount: 0)
        }
        guard faces.count == 1, let face = faces.first else { return FaceSample(faceCount: faces.count) }
        var sample = FaceSample(faceCount: 1, eyeOpenness: eyeOpenness(face))

        // Solo de frente y cerca: de perfil o lejos, la huella no se parece a la registrada.
        let box = face.boundingBox
        let yaw = abs(face.yaw?.doubleValue ?? 0), roll = abs(face.roll?.doubleValue ?? 0)
        guard box.width >= 0.14, yaw < 0.4, roll < 0.4 else { return sample }

        // El recorte de la cara con un poco de margen, sin salirse de la imagen.
        let crop = box.insetBy(dx: -box.width * 0.12, dy: -box.height * 0.12)
            .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        let featurePrint = VNGenerateImageFeaturePrintRequest()
        featurePrint.regionOfInterest = crop
        featurePrint.imageCropAndScaleOption = .scaleFill
        if (try? handler.perform([featurePrint])) != nil {
            sample.print = featurePrint.results?.first
        }
        return sample
    }

    /// Alto entre ancho de cada ojo, promediado: baja mucho al parpadear.
    private static func eyeOpenness(_ face: VNFaceObservation) -> Double? {
        let eyes = [face.landmarks?.leftEye, face.landmarks?.rightEye].compactMap { $0 }
        let ratios = eyes.compactMap { eye -> Double? in
            let points = eye.normalizedPoints
            guard points.count >= 4 else { return nil }
            let xs = points.map(\.x), ys = points.map(\.y)
            let width = (xs.max() ?? 0) - (xs.min() ?? 0)
            guard width > 0 else { return nil }
            return Double(((ys.max() ?? 0) - (ys.min() ?? 0)) / width)
        }
        guard !ratios.isEmpty else { return nil }
        return ratios.reduce(0, +) / Double(ratios.count)
    }
}

/// Tu cara registrada: las huellas de los cuadros que se tomaron y cuánto pueden diferir de ellas los
/// cuadros de un escaneo.
struct FaceTemplate: @unchecked Sendable {
    let prints: [VNFeaturePrintObservation]
    /// La distancia máxima a la huella más parecida para contar como tu cara.
    let threshold: Float

    /// Las huellas variaron entre sí al registrarlas (la cabeza se movió un poco, cambió la luz): un
    /// escaneo puede variar algo más que eso, pero no mucho. Se usa el percentil 90 de esas distancias
    /// para que un cuadro raro no lo afloje.
    init?(prints: [VNFeaturePrintObservation]) {
        guard prints.count >= 8 else { return nil }
        var distances: [Float] = []
        for i in prints.indices {
            for j in prints.indices where j > i {
                var distance: Float = 0
                if (try? prints[i].computeDistance(&distance, to: prints[j])) != nil { distances.append(distance) }
            }
        }
        guard !distances.isEmpty else { return nil }
        distances.sort()
        let spread = distances[min(distances.count - 1, Int(Double(distances.count) * 0.9))]
        self.init(prints: prints, threshold: spread * Self.tolerance)
    }

    init(prints: [VNFeaturePrintObservation], threshold: Float) {
        self.prints = prints
        self.threshold = threshold
    }

    /// Cuánto más que entre tus propias huellas se le permite a un escaneo.
    static let tolerance: Float = 1.15

    /// La distancia a la huella registrada más parecida.
    func distance(to print: VNFeaturePrintObservation) -> Float? {
        prints.compactMap { stored -> Float? in
            var distance: Float = 0
            return (try? print.computeDistance(&distance, to: stored)) != nil ? distance : nil
        }.min()
    }

    // MARK: - Guardar

    func archived() -> Data? {
        let data = prints.compactMap { try? NSKeyedArchiver.archivedData(withRootObject: $0, requiringSecureCoding: true) }
        guard data.count == prints.count else { return nil }
        return try? JSONEncoder().encode(Stored(prints: data, threshold: threshold))
    }

    static func unarchived(_ data: Data) -> FaceTemplate? {
        guard let stored = try? JSONDecoder().decode(Stored.self, from: data) else { return nil }
        let prints = stored.prints.compactMap {
            try? NSKeyedUnarchiver.unarchivedObject(ofClass: VNFeaturePrintObservation.self, from: $0)
        }
        guard prints.count == stored.prints.count, !prints.isEmpty else { return nil }
        return FaceTemplate(prints: prints, threshold: stored.threshold)
    }

    private struct Stored: Codable {
        let prints: [Data]
        let threshold: Float
    }
}
