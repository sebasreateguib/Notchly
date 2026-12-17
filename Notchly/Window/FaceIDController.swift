import AppKit
import SwiftUI
import os

// La idea (un botón «Face ID» en la pantalla bloqueada que escanea y escribe la contraseña) viene de
// DynamicNotch (GPL-3.0), de jackson-storm: https://github.com/jackson-storm/DynamicNotch. Allí basta
// con cualquier cara que mire la cámara; aquí tiene que ser la tuya (FaceTemplate).

/// Face ID en la pantalla bloqueada. No se activa solo: colgando del notch hay un botón «Face ID» (con la
/// carátula a pantalla completa, donde taparía el reloj, está en su esquina de abajo a la izquierda) y, al
/// tocarlo, la cámara busca tu cara. Si es la tuya (y parpadeas, si así lo pediste en Ajustes),
/// escribe tu contraseña en el campo de macOS y aprieta Return.
///
/// - Tres intentos fallidos en un mismo bloqueo y el botón se va hasta el próximo: queda la contraseña
///   o Touch ID.
/// - Con dos caras frente a la cámara no reconoce a nadie.
/// - Antes de escribir, comprueba que la Mac siga bloqueada: la contraseña nunca va a otra app.
@MainActor
final class FaceIDController {
    /// Muestra Face ID en el notch (o lo quita, con `nil`).
    private let present: (FaceIDPresentation?) -> Void
    /// Empieza un escaneo: el reproductor a pantalla completa se reduce, para que se vea el notch.
    private let onScanStart: () -> Void
    /// La carátula a pantalla completa está a la vista: ella muestra el botón y el del notch se esconde.
    private let isArtworkExpanded: () -> Bool
    /// Si se puede empezar un escaneo (para el botón de la carátula).
    private let onReadyChanged: (Bool) -> Void

    private let lockMonitor = ScreenLockMonitor()
    private let scanner = FaceScanner()
    private var space: NotchSpace?
    private var panel: LockScreenPanel?
    private var timer: Timer?
    private var defaultsObserver: NSObjectProtocol?
    private let log = Logger(subsystem: "com.notchly.Notchly", category: "FaceID")

    private var isSetUp = FaceIDVault.isSetUp
    private var phase = FaceIDPresentation.Phase.locked
    private var failures = 0
    private var presented: FaceIDPresentation?
    /// El último clic del sistema que ya se miró (para los que no le llegan al botón).
    private var lastClickSeen: TimeInterval = 0

    // Estado del escaneo en curso.
    private var template: FaceTemplate?
    private var deadline = Date.distantPast
    private var matches = 0
    private var lastMatch = Date.distantPast
    private var openEyes: Double = 0
    private var sawEyesClosed = false
    private var blinked = false
    private var scanStartedAt = Date.distantPast
    private var matchedAt: Date?

    private static let maxFailures = 3
    private static let scanTime: TimeInterval = 8
    /// Cuadros que tienen que parecerse a tu cara (no hace falta que sean seguidos).
    private static let requiredMatches = 4
    /// Lo mínimo que se ve la cara buscando, aunque te reconozca al instante (si no, ni se ve).
    private static let minimumScan: TimeInterval = 1.2
    /// La contraseña se escribe cuando la animación ya cerró el círculo y dibujó el check (~1 s).
    private static let typeDelay: Duration = .milliseconds(950)
    /// Ya desbloqueada, la animación termina en el notch del escritorio.
    private static let successHold: TimeInterval = 1.6
    /// Como el botón de DynamicNotch: solo «Face ID», chico, para no tapar «Touch ID or Enter Password».
    private static let buttonSize = CGSize(width: 86, height: 28)
    /// Entre el notch y el botón.
    private static let buttonGap: CGFloat = 10

    init(present: @escaping (FaceIDPresentation?) -> Void, onScanStart: @escaping () -> Void,
         isArtworkExpanded: @escaping () -> Bool, onReadyChanged: @escaping (Bool) -> Void) {
        self.present = present
        self.onScanStart = onScanStart
        self.isArtworkExpanded = isArtworkExpanded
        self.onReadyChanged = onReadyChanged
    }

    func start() {
        Task.detached(priority: .utility) { FaceIDVault.sealIfNeeded() }
        lockMonitor.start()
        scanner.onSample = { [weak self] sample in self?.handle(sample) }
        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.isSetUp = FaceIDVault.isSetUp }
        }
        let timer = Timer(timeInterval: 0.15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sync() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func tearDown() {
        timer?.invalidate()
        timer = nil
        if let defaultsObserver { NotificationCenter.default.removeObserver(defaultsObserver) }
        defaultsObserver = nil
        scanner.stop()
        lockMonitor.stop()
        if let panel {
            space?.remove(panel)
            panel.orderOut(nil)
        }
        space?.destroy()
        space = nil
    }

    // MARK: - Estado

    private var isAvailable: Bool { NotchSettings.faceID && isSetUp }

    private func sync() {
        let locked = lockMonitor.isLocked && !lockMonitor.isScreenAsleep
        guard locked, isAvailable else {
            // Te reconoció y ya se desbloqueó: la animación termina en el notch, fuera de la pantalla bloqueada.
            if !lockMonitor.isLocked, phase == .matched, let matchedAt,
               Date().timeIntervalSince(matchedAt) < Self.successHold {
                setButtonVisible(false)
                show(FaceIDPresentation(phase: .matched, style: NotchSettings.faceIDStyle, isLocked: false))
                return
            }
            if !lockMonitor.isLocked {
                failures = 0
                if phase != .locked { cancelScan() }
            } else if phase == .searching || phase == .blink {
                cancelScan()  // se durmió la pantalla
            }
            setButtonVisible(false)
            show(nil)
            return
        }
        if phase == .searching || phase == .blink, Date() > deadline { fail() }
        // Solo en reposo: mientras escanea o muestra el fallo, el notch crecido ocupa ese lugar.
        setButtonVisible(phase == .locked && failures < Self.maxFailures)
        checkMissedClick()
        let style = NotchSettings.faceIDStyle
        show(FaceIDPresentation(phase: phase, style: style))
    }

    private func show(_ presentation: FaceIDPresentation?) {
        let shown = presentation?.isShown == true ? presentation : nil
        guard shown != presented else { return }
        presented = shown
        present(shown)
    }

    // MARK: - Escaneo

    func activate() {
        guard phase == .locked || phase == .failed, failures < Self.maxFailures, isAvailable,
              lockMonitor.isLocked else { return }
        guard let template = template ?? FaceIDVault.template() else {
            log.error("no hay cara registrada")
            return
        }
        self.template = template
        do {
            try scanner.start()
        } catch {
            log.error("no se pudo abrir la cámara: \(String(describing: error), privacy: .public)")
            fail()
            return
        }
        onScanStart()
        matches = 0
        openEyes = 0
        sawEyesClosed = false
        blinked = false
        lastMatch = .distantPast
        deadline = Date().addingTimeInterval(Self.scanTime)
        scanStartedAt = Date()
        matchedAt = nil
        phase = .searching
        sync()
    }

    private func handle(_ sample: FaceSample) {
        guard phase == .searching || phase == .blink, let template else { return }
        // Dos caras: no se sabe quién mira, se empieza de nuevo.
        guard sample.faceCount <= 1 else {
            matches = 0
            return
        }
        if let print = sample.print, let distance = template.distance(to: print) {
            let isMatch = distance <= template.threshold
            log.debug("distancia \(distance, privacy: .public) (umbral \(template.threshold, privacy: .public))")
            if isMatch {
                matches += 1
                lastMatch = Date()
            } else {
                matches = max(0, matches - 1)
            }
        }
        // El parpadeo cuenta solo con tu cara a la vista (no hace un segundo que se parecía).
        if let openness = sample.eyeOpenness, Date().timeIntervalSince(lastMatch) < 1 {
            openEyes = max(openEyes * 0.98, openness)
            if openness < openEyes * 0.6 { sawEyesClosed = true }
            if sawEyesClosed, openness > openEyes * 0.85 { blinked = true }
        }
        guard matches >= Self.requiredMatches, Date().timeIntervalSince(scanStartedAt) >= Self.minimumScan else { return }
        if NotchSettings.faceIDBlink, !blinked {
            if phase != .blink {
                phase = .blink
                sync()
            }
            return
        }
        succeed()
    }

    private func succeed() {
        scanner.stop()
        phase = .matched
        matchedAt = Date()
        sync()
        Task { [weak self] in
            // Primero se ve la animación (el círculo y el check); después se escribe la contraseña.
            try? await Task.sleep(for: Self.typeDelay)
            guard let self, self.phase == .matched else { return }
            // Solo si sigue bloqueada: si no, la contraseña iría a la app que tenga el foco.
            guard self.lockMonitor.isLocked, let password = FaceIDVault.password() else {
                self.reset(after: .seconds(1))
                return
            }
            NSApp.deactivate()
            LoginTyper.type(password)
            // Si en un rato sigue bloqueada (cambiaste la contraseña de macOS, por ejemplo), vuelve el botón.
            self.reset(after: .seconds(4))
        }
    }

    private func fail() {
        scanner.stop()
        failures += 1
        phase = .failed
        sync()
        reset(after: .seconds(1.8))
    }

    private func cancelScan() {
        scanner.stop()
        phase = .locked
        template = nil
    }

    private func reset(after delay: Duration) {
        Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard let self, self.phase == .matched || self.phase == .failed else { return }
            self.phase = .locked
            self.template = nil
            self.sync()
        }
    }

    // MARK: - Botón

    /// `ready`: se puede empezar un escaneo. El botón sale en la carátula o colgando del notch, no en los dos.
    private func setButtonVisible(_ ready: Bool) {
        onReadyChanged(ready)
        if ready, !isArtworkExpanded() {
            let panel = self.panel ?? makePanel()
            guard let screen = Self.screen() else { return }
            let frame = Self.buttonFrame(on: screen)
            if panel.frame != frame { panel.setFrame(frame, display: true) }
            guard !panel.isVisible else { return }
            panel.orderFrontRegardless()
            // En el Space de la pantalla bloqueada (nivel 400), como el reproductor.
            let space = self.space ?? NotchSpace(level: NotchSpace.lockScreenLevel)
            self.space = space
            space.moveExclusively(panel)
            lastClickSeen = ProcessInfo.processInfo.systemUptime
        } else if let panel, panel.isVisible {
            panel.orderOut(nil)
        }
    }

    private func makePanel() -> LockScreenPanel {
        let panel = LockScreenPanel(contentRect: NSRect(origin: .zero, size: Self.buttonSize))
        // Encima del reproductor a pantalla completa y de su mini.
        panel.level = NSWindow.Level(rawValue: panel.level.rawValue + 2)
        panel.contentView = FixedSizeHost(size: Self.buttonSize,
                                          rootView: FaceIDLockButton { [weak self] in self?.activate() })
        self.panel = panel
        return panel
    }

    /// Por si la pantalla bloqueada no le pasa el clic al botón: un clic del sistema sobre él que no le
    /// llegó cuenta igual.
    private func checkMissedClick() {
        guard let panel, panel.isVisible else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let clickedAt = now - CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .leftMouseDown)
        guard clickedAt > lastClickSeen else { return }
        lastClickSeen = clickedAt
        let reached = panel.lastMouseDownUptime >= clickedAt - 0.25
        if !reached, panel.frame.insetBy(dx: -4, dy: -4).contains(NSEvent.mouseLocation) { activate() }
    }

    /// Colgando del notch, arriba al centro: lejos del login de macOS, y donde después crece Face ID.
    private static func buttonFrame(on screen: NSScreen) -> NSRect {
        let notchHeight = NotchGeometry.notchSize(on: screen).height
        return NSRect(x: floor(screen.frame.midX - buttonSize.width / 2),
                      y: screen.frame.maxY - notchHeight - buttonGap - buttonSize.height,
                      width: buttonSize.width, height: buttonSize.height)
    }

    private static func screen() -> NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main
    }
}

/// El botón de la pantalla bloqueada: una cápsula de cristal con «Face ID» (LockScreenFaceIDButtonView de
/// DynamicNotch).
private struct FaceIDLockButton: View {
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Text(verbatim: "Face ID")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.ultraThinMaterial, in: Capsule())
                .background(Capsule().fill(.white.opacity(isHovering ? 0.16 : 0.06)))
                .overlay(Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 1))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .environment(\.colorScheme, .dark)
    }
}
