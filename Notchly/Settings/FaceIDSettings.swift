import AVFoundation
import Combine
import SwiftUI
import Vision

/// Ajustes → Lock Screen → Face ID: prenderlo, registrar tu cara y elegir cómo se ve en el notch.
struct FaceIDSettingsSection: View {
    @AppStorage(NotchSettings.faceIDKey) private var enabled = NotchSettings.faceIDDefault
    @AppStorage(NotchSettings.faceIDStyleKey) private var style = FaceIDStyle.expanded.rawValue
    @AppStorage(NotchSettings.faceIDBlinkKey) private var blink = NotchSettings.faceIDBlinkDefault
    @AppStorage(NotchSettings.faceIDEnrolledAtKey) private var enrolledAt: Double = 0
    @State private var isSetUp = FaceIDVault.isSetUp
    @State private var showsSetup = false
    @State private var hasAccessibility = AXIsProcessTrusted()
    private let recheck = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        Section {
            Toggle(isOn: $enabled) {
                Text("Face ID")
                Text("A Face ID button on the lock screen, below the notch or in the corner of the full-screen artwork. Tap it and the camera looks for your face; if it's you, Notchly types your password for you. It never starts on its own.")
            }
            .disabled(!isSetUp)
            LabeledContent {
                if isSetUp {
                    HStack {
                        Button("Set Up Again…") { showsSetup = true }
                        Button("Delete", role: .destructive) { erase() }
                    }
                } else {
                    Button("Set Up…") { showsSetup = true }
                }
            } label: {
                Text("Your face")
                Text(isSetUp ? "Registered \(enrolledDate)." : "Register your face and your Mac password. Both stay in your login keychain, on this Mac.")
            }
            LabeledContent {
                if hasAccessibility {
                    Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                } else {
                    Button("Allow…") {
                        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
                    }
                }
            } label: {
                Text("Type the password")
                Text("Needs Accessibility, so Notchly can type your password on the lock screen.")
            }
            Toggle(isOn: $blink) {
                Text("Require a blink")
                Text("After recognizing you, Face ID waits for you to blink. A photo doesn't blink.")
            }
            .disabled(!isSetUp)
        } header: {
            Text("Face ID")
        } footer: {
            Text("This isn't the iPhone's Face ID: your Mac's camera has no depth sensor, and macOS doesn't let apps use secure face recognition. Someone who looks a lot like you, or a video of you, might get in. Three failed tries and the button goes away until the next lock.")
        }
        .sheet(isPresented: $showsSetup) {
            FaceIDSetupSheet { saved in
                showsSetup = false
                if saved {
                    enrolledAt = Date().timeIntervalSince1970
                    enabled = true
                }
                isSetUp = FaceIDVault.isSetUp
            }
            .buttonStyle(.automatic)  // los de la hoja son los de macOS, no los del panel
        }
        .onReceive(recheck) { _ in hasAccessibility = AXIsProcessTrusted() }

        Section("Face ID appearance") {
            StyleTiles(selection: $style, styles: FaceIDStyle.allCases, name: \.name) { style in
                FaceIDStylePreview(style: style)
            }
        }
    }

    private var enrolledDate: String {
        guard enrolledAt > 0 else { return "on this Mac" }
        return "on " + Date(timeIntervalSince1970: enrolledAt).formatted(date: .abbreviated, time: .omitted)
    }

    private func erase() {
        FaceIDVault.erase()
        enabled = false
        enrolledAt = 0
        isSetUp = FaceIDVault.isSetUp
    }
}

/// Las dos formas de Face ID en el notch, en chico (las vistas previas de DynamicNotch).
private struct FaceIDStylePreview: View {
    let style: FaceIDStyle

    var body: some View {
        Group {
            switch style {
            case .expanded:
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(.black)
                        .overlay {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(.green.opacity(0.3), lineWidth: 1)
                        }
                    FaceIDScanGlyph(media: .idle)
                        .frame(width: 42, height: 42)
                }
                .frame(width: 64, height: 64)
            case .compact:
                ZStack {
                    Capsule()
                        .fill(.black)
                        .overlay {
                            Capsule()
                                .stroke(.white.opacity(0.2), lineWidth: 1)
                        }
                    HStack {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(.white)
                        Spacer()
                        FaceIDScanGlyph(media: .idle)
                            .frame(width: 26, height: 26)
                    }
                    .padding(.horizontal, 12)
                }
                .frame(width: 170, height: 40)
            }
        }
        .environment(\.colorScheme, .dark)
    }
}

// MARK: - Registrar tu cara

/// Dos pasos: tu contraseña de macOS (se comprueba antes de guardarla) y tu cara, mirando a la cámara
/// mientras mueves la cabeza despacio.
private struct FaceIDSetupSheet: View {
    let done: (Bool) -> Void

    private enum Step { case password, camera, saved }
    @State private var step = Step.password
    @State private var password = ""
    @State private var isChecking = false
    @State private var error: String?
    @State private var enrollment = FaceEnrollment()
    /// Ya está guardada: se ve el visto un momento antes de pasar al último paso.
    @State private var isFaceSaved = false

    var body: some View {
        VStack(spacing: 16) {
            switch step {
            case .password: passwordStep
            case .camera: cameraStep
            case .saved: savedStep
            }
        }
        .padding(24)
        .frame(width: 400)
        .onDisappear { enrollment.stop() }
    }

    private var passwordStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Set Up Face ID", systemImage: "faceid")
                .font(.title2.weight(.semibold))
            Text("First, your Mac password. Notchly types it on the lock screen when it recognizes you, so it's checked now and kept in your login keychain.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            SecureField("Password for \(NSUserName())", text: $password)
                .textFieldStyle(.roundedBorder)
                .onSubmit(checkPassword)
            if let error {
                Text(error).foregroundStyle(.red).font(.callout)
            }
            HStack {
                Button("Cancel") { done(false) }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                if isChecking { ProgressView().controlSize(.small) }
                Button("Continue", action: checkPassword)
                    .keyboardShortcut(.defaultAction)
                    .disabled(password.isEmpty || isChecking)
            }
        }
    }

    private var cameraStep: some View {
        VStack(spacing: 14) {
            Text(enrollment.message)
                .font(.headline)
                .multilineTextAlignment(.center)
                .frame(height: 40)
            FaceScanRing(progress: enrollment.progress, isSeeing: enrollment.isSeeing, isDone: isFaceSaved) {
                CameraPreview(session: enrollment.scanner.captureSession)
            }
            if let error {
                Text(error).foregroundStyle(.red).font(.callout).multilineTextAlignment(.center)
            }
            HStack {
                Button("Cancel") { done(false) }
                    .keyboardShortcut(.cancelAction)
                    .disabled(isFaceSaved)
                Spacer()
            }
        }
        .task { await startCamera() }
        .onChange(of: enrollment.template != nil) { _, finished in
            guard finished, let template = enrollment.template else { return }
            enrollment.stop()
            if FaceIDVault.save(password: password, template: template) {
                password = ""
                isFaceSaved = true
                Task {
                    try? await Task.sleep(for: .seconds(1.4))
                    withAnimation(.smooth(duration: 0.3)) { step = .saved }
                }
            } else {
                error = "Couldn't save to your keychain."
            }
        }
    }

    private var savedStep: some View {
        VStack(spacing: 14) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 56))
                .foregroundStyle(.green)
            Text("Face ID is ready")
                .font(.title2.weight(.semibold))
            Text("Lock your Mac and tap Face ID. If it doesn't recognize you in some light, set it up again there.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button("Done") { done(true) }
                .keyboardShortcut(.defaultAction)
        }
    }

    private func checkPassword() {
        guard !password.isEmpty, !isChecking else { return }
        isChecking = true
        error = nil
        let candidate = password
        Task {
            let valid = await Task.detached { FaceIDVault.verify(password: candidate) }.value
            isChecking = false
            if valid {
                step = .camera
            } else {
                error = "That isn't the password for \(NSUserName())."
            }
        }
    }

    private func startCamera() async {
        guard await FaceScanner.requestCameraAccess() else {
            error = "Notchly needs the camera. Allow it in System Settings → Privacy & Security → Camera."
            return
        }
        do {
            try enrollment.start()
        } catch {
            self.error = "Couldn't open the camera."
        }
    }
}

/// Junta las huellas de tu cara mientras miras la cámara: una cada 0,2 s, con una sola cara a la vista.
@MainActor
@Observable
private final class FaceEnrollment {
    let scanner = FaceScanner()
    private(set) var prints: [VNFeaturePrintObservation] = []
    private(set) var template: FaceTemplate?
    private(set) var message = "Look at the camera"
    private var lastPrint = Date.distantPast
    /// Hay una sola cara, de frente y cerca.
    private(set) var isSeeing = false
    private var lastSeen = Date.distantPast

    static let target = 30

    var progress: Double { Double(prints.count) / Double(Self.target) }

    func start() throws {
        scanner.onSample = { [weak self] sample in self?.handle(sample) }
        try scanner.start()
    }

    func stop() {
        scanner.onSample = nil
        scanner.stop()
    }

    private func handle(_ sample: FaceSample) {
        guard template == nil else { return }
        guard let print = sample.print else {
            // Un cuadro suelto sin cara no cuenta: el anillo y el texto parpadearían.
            guard Date().timeIntervalSince(lastSeen) > 0.4 else { return }
            isSeeing = false
            message = switch sample.faceCount {
            case 0: "Look at the camera"
            case 1: "Face the camera, a little closer"
            default: "Only you should be in front of the camera"
            }
            return
        }
        lastSeen = Date()
        isSeeing = true
        message = "Move your head slowly in a circle"
        guard Date().timeIntervalSince(lastPrint) >= 0.2 else { return }
        lastPrint = Date()
        prints.append(print)
        if prints.count >= Self.target {
            message = "Done"
            template = FaceTemplate(prints: prints)
        }
    }
}

/// Lo que ve la cámara, como en un espejo.
private struct CameraPreview: NSViewRepresentable {
    let session: AVCaptureSession

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        layer.connection?.automaticallyAdjustsVideoMirroring = false
        layer.connection?.isVideoMirrored = true
        view.layer = layer
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
