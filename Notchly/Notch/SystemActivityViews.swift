import SwiftUI

// Batería baja y llena, grabación de pantalla, hotspot y Face ID, portados de DynamicNotch (GPL-3.0),
// de jackson-storm: https://github.com/jackson-storm/DynamicNotch
//
// Igual que allá, el notch mismo crece hasta el tamaño de cada actividad (las medidas, los radios y
// los springs son los suyos) y el contenido entra desenfocado, achicado al tamaño del notch y subido,
// y sale igual. Las vistas son las de DynamicNotch con su tipografía, colores y paddings.

// MARK: - Modelos

/// La batería bajó del umbral o terminó de cargar.
struct BatteryNotice: Equatable {
    enum Kind { case low, full }

    let kind: Kind
    /// 0 a 1.
    let fraction: Float
    let style: BatteryAlertStyle
    /// Con el modo de bajo consumo, todo va en amarillo (como en DynamicNotch).
    var isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled

    var percent: Int { max(0, min(100, Int((fraction * 100).rounded()))) }

    var tint: Color {
        if isLowPowerMode { return .yellow }
        return kind == .low ? .red : .green
    }
}

/// Unos audífonos que se acaban de conectar, con el estilo de Ajustes.
struct HeadphonesNotice: Equatable {
    var device: HeadphonesActivity
    var style: HeadphonesStyle
    var batteryStyle: HeadphonesBatteryStyle
}

/// Conectada al hotspot de un iPhone. La batería de ese iPhone, si macOS la sabe.
struct HotspotActivity: Equatable {
    var battery: Int?
}

/// Face ID en la pantalla bloqueada, como lo muestra el notch.
struct FaceIDPresentation: Equatable {
    enum Phase: Equatable {
        /// Bloqueada, sin escanear: solo se ve con el estilo compacto (el candado).
        case locked
        /// Buscando tu cara.
        case searching
        /// Ya te reconoció: falta que parpadees.
        case blink
        /// Eras tú: se escribe la contraseña.
        case matched
        /// No te reconoció (o se acabó el tiempo).
        case failed
    }

    var phase: Phase
    var style: FaceIDStyle
    /// La Mac sigue bloqueada: el notch tiene que estar en la pantalla bloqueada. Ya desbloqueada (la
    /// animación de reconocido terminando), vuelve al escritorio.
    var isLocked = true

    /// Expandido: solo mientras escanea. Compacto: el candado se queda todo el bloqueo.
    var isShown: Bool { style == .compact || phase != .locked }

    /// En el estilo compacto, el candado crece y sale la cara (DynamicNotch: escaneando o reconocido).
    var isCompactScanning: Bool { phase == .searching || phase == .blink || phase == .matched }

    var media: FaceIDScanMedia {
        switch phase {
        case .locked: .idle
        case .searching, .blink: .scanning
        case .matched: .success
        case .failed: .failure
        }
    }

    /// DynamicNotch: verde mientras escanea o te reconoce; blanco apagado si falla.
    var tint: Color { phase == .failed ? .white : .green }
}

// MARK: - Medidas (DynamicNotch)

/// Las medidas de DynamicNotch. Allá el notch en reposo mide el notch físico + 16 de ancho (con las
/// orejas de arriba) y su alto; cada actividad le suma algo a eso y trae sus radios. `baseRadius` es un
/// tercio del alto.
enum DynamicNotchMetrics {
    static func base(_ notch: CGSize) -> CGSize {
        CGSize(width: notch.width + 16, height: notch.height)
    }

    static func baseRadius(_ notch: CGSize) -> CGFloat { notch.height / 3 }

    /// Los radios del notch con una actividad compacta (del alto del notch).
    static func compactRadii(_ notch: CGSize) -> (top: CGFloat, bottom: CGFloat) {
        let base = baseRadius(notch)
        return (top: base - 4, bottom: base)
    }

    /// Show/hide de DynamicNotch (NotchAnimations): el notch y el contenido con el mismo spring.
    static let show = Animation.spring(response: 0.48, dampingFraction: 0.76, blendDuration: 0.3)
    static let hide = Animation.spring(response: 0.52, dampingFraction: 0.76, blendDuration: 0.3)
    /// Un cambio de tamaño con la misma actividad (el candado que crece al escanear).
    static let update = Animation.spring(response: 0.48)
    /// Cuánto se queda la batería baja o llena (lo que trae DynamicNotch).
    static let batteryHold: Duration = .seconds(4)
    /// Cuánto se quedan los audífonos que se conectan (lo que trae DynamicNotch).
    static let headphonesHold: Duration = .seconds(5)
}

extension NotchIsland {
    /// Las actividades que vienen de DynamicNotch y se animan como allá.
    var isDynamicNotch: Bool {
        switch self {
        case .battery, .faceID, .recording, .hotspot, .headphones, .dictation: true
        default: false
        }
    }

    /// El cuerpo, sin las orejas: DynamicNotch mide el notch con ellas.
    func dynamicNotchBodySize(notch: CGSize) -> CGSize {
        let frame = dynamicNotchFrame(notch: notch)
        return CGSize(width: frame.size.width - 2 * frame.radii.top, height: frame.size.height)
    }

    /// Tamaño completo (con las orejas de arriba) y radios, como `compactSize` y `compactCornerRadius` de
    /// cada contenido de DynamicNotch.
    func dynamicNotchFrame(notch: CGSize) -> (size: CGSize, radii: (top: CGFloat, bottom: CGFloat)) {
        let base = DynamicNotchMetrics.base(notch)
        let baseRadius = DynamicNotchMetrics.baseRadius(notch)
        let compact = DynamicNotchMetrics.compactRadii(notch)
        func grown(_ width: CGFloat, _ height: CGFloat) -> CGSize {
            CGSize(width: base.width + width, height: base.height + height)
        }
        switch self {
        case .battery(let notice):
            switch (notice.kind, notice.style) {
            case (_, .compact): return (grown(180, 0), compact)
            case (.low, .standard): return (grown(130, 75), (22, 40))
            case (.full, .standard): return (grown(90, 70), (18, 36))
            }
        case .faceID(let face):
            if face.style == .expanded {
                return (grown(40, 125), (24, 44))
            }
            return face.isCompactScanning
                ? (grown(95, 10), (max(4, baseRadius - 2), baseRadius + 3))
                : (grown(55, 0), compact)
        case .recording(_, let style):
            return (grown(style == .timer ? 115 : 60, 0), compact)
        case .hotspot(let style, _):
            return (grown(style == .battery ? 100 : 80, 0), compact)
        case .headphones(let notice):
            // BluetoothConnectedNotchContent: la tarjeta mide 95 de alto, no 95 más que el notch.
            if notice.style == .detailed {
                return (CGSize(width: base.width + 145, height: max(base.height, 95)), (20, 38))
            }
            // DynamicNotch crece 65 con el anillo, porque su SF Symbol es angosto; con la foto (dos AirPods
            // de lado) el ala izquierda necesita lo mismo que con el porcentaje.
            return (grown(95, 0), compact)
        case .dictation:
            // El texto y la llama, a cada lado del notch físico; «Didn't catch that» es el que más ocupa.
            return (grown(244, 0), compact)
        default:
            return (base, compact)
        }
    }
}

// MARK: - Transición (DynamicNotch)

/// `NotchTransitionModifier` de DynamicNotch.
struct DynamicNotchTransitionModifier: ViewModifier {
    var blur: CGFloat = 0
    var opacity: Double = 1
    var offsetY: CGFloat = 0
    var scaleX: CGFloat = 1
    var scaleY: CGFloat = 1

    func body(content: Content) -> some View {
        content
            .scaleEffect(x: max(0.001, scaleX), y: max(0.001, scaleY), anchor: .center)
            .offset(y: offsetY)
            .blur(radius: max(0, blur))
            .opacity(max(0, min(1, opacity)))
    }
}

extension AnyTransition {
    /// `notchCompact` de DynamicNotch (NotchTransitionMetrics): el contenido entra y sale achicado al
    /// tamaño del notch en reposo, subido el 70 % de lo que crece hacia abajo, desenfocado y transparente.
    static func dynamicNotch(size: CGSize, base: CGSize) -> AnyTransition {
        let offsetY = -(max(0, size.height - base.height) * 0.7)
        let scaleX = size.width > base.width && base.width > 0 ? min(1, max(0.1, base.width / size.width)) : 1
        let scaleY = size.height > base.height ? 1 - min(1, (size.height - base.height) / 140) * 0.6 : 1
        let modifier = AnyTransition.modifier(
            active: DynamicNotchTransitionModifier(blur: 10, opacity: 0, offsetY: offsetY,
                                                   scaleX: scaleX, scaleY: scaleY),
            identity: DynamicNotchTransitionModifier()
        )
        return .asymmetric(insertion: modifier.animation(DynamicNotchMetrics.show),
                           removal: modifier.animation(DynamicNotchMetrics.hide))
    }

    /// `blurAndFade` de DynamicNotch.
    static var blurAndFade: AnyTransition {
        .modifier(active: BlurFade(blur: 15, opacity: 0), identity: BlurFade(blur: 0, opacity: 1))
    }
}

private struct BlurFade: ViewModifier {
    let blur: CGFloat
    let opacity: Double

    func body(content: Content) -> some View {
        content.blur(radius: blur).opacity(opacity)
    }
}

/// `ResizeAwareBlurModifier` de DynamicNotch (sin los gestos): mientras el notch cambia de tamaño, el
/// contenido se estira con él y se desenfoca según cuánto le falta para llegar.
struct ResizeAwareBlur: AnimatableModifier {
    private var width: CGFloat
    private var height: CGFloat
    private let targetWidth: CGFloat
    private let targetHeight: CGFloat

    init(size: CGSize) {
        width = size.width
        height = size.height
        targetWidth = size.width
        targetHeight = size.height
    }

    nonisolated var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(width, height) }
        set {
            width = newValue.first
            height = newValue.second
        }
    }

    func body(content: Content) -> some View {
        let progress = max(Self.delta(width, targetWidth), Self.delta(height, targetHeight))
        content
            .scaleEffect(x: targetWidth > 0 ? width / targetWidth : 1,
                         y: targetHeight > 0 ? height / targetHeight : 1, anchor: .center)
            .blur(radius: progress * 20)
            .opacity(max(0, 1 - Double(progress) * 0.9))
    }

    private static func delta(_ value: CGFloat, _ target: CGFloat) -> CGFloat {
        guard target > 0 else { return 0 }
        return min((abs(target - value) / target) / 0.1, 1)
    }
}

// MARK: - Contenido

/// Lo que va dentro del notch con cada actividad. Mide lo mismo que el notch (con las orejas).
struct DynamicActivityView: View {
    let island: NotchIsland

    var body: some View {
        switch island {
        case .battery(let notice):
            if notice.kind == .low {
                LowPowerNotchView(notice: notice)
            } else {
                FullPowerNotchView(notice: notice)
            }
        case .faceID(let face):
            if face.style == .expanded {
                FaceIDNotchView(presentation: face)
            } else {
                LockScreenFaceIDNotchView(presentation: face)
            }
        case .recording(let since, let style):
            ScreenRecordingNotchView(since: since, style: style)
        case .hotspot(let style, let battery):
            HotspotActiveNotchView(style: style, batteryLevel: battery)
        case .headphones(let notice):
            if notice.style == .detailed {
                HeadphonesDetailedNotchView(notice: notice)
            } else {
                HeadphonesCompactNotchView(notice: notice)
            }
        case .dictation(let phase):
            DictationNotchView(phase: phase)
        default:
            EmptyView()
        }
    }
}

/// `NotchCompactContainerView` de DynamicNotch: una cosa a cada lado del notch físico.
struct DynamicCompactLayout<Leading: View, Trailing: View>: View {
    var leadingPadding: CGFloat = 14
    var trailingPadding: CGFloat = 16
    @ViewBuilder let leading: Leading
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack {
            leading
            Spacer(minLength: 0)
            trailing
        }
        .padding(.leading, leadingPadding)
        .padding(.trailing, trailingPadding)
    }
}

// MARK: Batería

/// `BatteryCompactStatusView` de DynamicNotch: «Low Battery» a la izquierda y «20 % ▭» a la derecha.
struct BatteryCompactStatusView: View {
    let title: String
    let batteryLevel: Int
    let tint: Color

    var body: some View {
        DynamicCompactLayout(leadingPadding: 16, trailingPadding: 16) {
            Text(verbatim: title)
                .font(.system(size: 14))
                .foregroundColor(.white)
        } trailing: {
            HStack(spacing: 6) {
                Text("\(batteryLevel)%")
                    .font(.system(size: 14))
                    .foregroundStyle(tint.gradient)

                HStack(spacing: 1.5) {
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(tint.opacity(0.3))
                        GeometryReader { geo in
                            let fraction = CGFloat(max(0, min(batteryLevel, 100))) / 100
                            Rectangle()
                                .fill(tint.gradient)
                                .frame(width: max(0, fraction * geo.size.width))
                        }
                    }
                    .frame(width: 28, height: 16)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(batteryLevel == 100 ? tint.gradient : tint.opacity(0.3).gradient)
                        .frame(width: 2, height: 6)
                }
            }
        }
    }
}

/// `LowPowerNotchView` de DynamicNotch.
struct LowPowerNotchView: View {
    let notice: BatteryNotice
    @State private var pulse = false

    var body: some View {
        if notice.style == .compact {
            BatteryCompactStatusView(title: "Low Battery", batteryLevel: notice.percent, tint: notice.tint)
        } else {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text("Battery Low")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white)
                            .lineLimit(1)
                        Text("\(notice.percent)%")
                            .font(.system(size: 13))
                            .fontWeight(.semibold)
                            .foregroundStyle(notice.tint)
                    }
                    description
                }
                Spacer()
                if notice.isLowPowerMode {
                    yellowIndicator
                } else {
                    redIndicator
                }
            }
            .padding(.top, 30)
            .padding(.leading, 45)
            .padding(.trailing, 40)
        }
    }

    @ViewBuilder
    private var description: some View {
        if notice.isLowPowerMode {
            let enabled = Text("Low Power Mode enabled").foregroundColor(.yellow)
            let rest = Text(", it is recommended to charge it.").foregroundColor(.gray.opacity(0.55))
            Text("\(enabled)\(rest)")
                .font(.system(size: 11, weight: .medium))
        } else {
            Text("Turn on Low Power Mode or it \nis recommended to charge it.")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.gray.opacity(0.55))
                .lineLimit(2)
        }
    }

    private var redIndicator: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 30)
                .fill(.red.opacity(0.2))
                .frame(width: 75, height: 45)

            HStack(spacing: 2) {
                RoundedRectangle(cornerRadius: 10)
                    .fill(.red.opacity(0.4))
                    .frame(width: 40, height: 24)
                RoundedRectangle(cornerRadius: 10)
                    .fill(.red.opacity(0.4))
                    .frame(width: 3, height: 8)
            }
            .padding(.trailing, 5)

            RoundedRectangle(cornerRadius: 8)
                .fill(Color.red.gradient)
                .frame(width: 8, height: 14)
                .opacity(pulse ? 1 : 0.3)
                .offset(x: -15)
                .onAppear { startPulse() }

            RoundedRectangle(cornerRadius: 30)
                .stroke(Color.red.opacity(0.9).gradient, lineWidth: 1.5)
                .frame(width: pulse ? 8 : 30, height: pulse ? 14 : 32)
                .offset(x: -15)
                .opacity(pulse ? 0.3 : 1)
        }
    }

    private var yellowIndicator: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 30)
                .fill(.yellow.opacity(0.2))
                .frame(width: 75, height: 45)

            HStack(spacing: 2) {
                RoundedRectangle(cornerRadius: 10)
                    .fill(.yellow.opacity(0.4))
                    .frame(width: 40, height: 24)
                RoundedRectangle(cornerRadius: 10)
                    .fill(.yellow.opacity(0.4))
                    .frame(width: 3, height: 8)
            }
            .padding(.trailing, 5)

            RoundedRectangle(cornerRadius: 8)
                .fill(.yellow.gradient)
                .frame(width: 8, height: 14)
                .offset(x: -15)
        }
    }

    private func startPulse() {
        pulse = false
        withAnimation(.easeInOut(duration: 1).repeatForever(autoreverses: true)) {
            pulse = true
        }
    }
}

/// `FullPowerNotchView` de DynamicNotch: la pila verde que late y, a los 2 s, el conector MagSafe
/// con su luz naranja que pasa a verde.
struct FullPowerNotchView: View {
    let notice: BatteryNotice

    @State private var pulse = false
    @State private var showBatteryIndicator = false
    @State private var changeBatteryIndicator = false

    var body: some View {
        if notice.style == .compact {
            BatteryCompactStatusView(title: "Full Battery", batteryLevel: notice.percent, tint: notice.tint)
        } else {
            detailStyle
        }
    }

    private var detailStyle: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text("Full Battery")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                    Text("\(notice.percent)%")
                        .font(.system(size: 13))
                        .fontWeight(.semibold)
                        .foregroundStyle(notice.tint)
                }
                Text("Your Mac is fully charged.")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.gray.opacity(0.55))
                    .lineLimit(1)
            }

            Spacer()

            if showBatteryIndicator {
                batteryIndicator(notice.isLowPowerMode ? .yellow : .green)
                    .transition(.blurAndFade.animation(.spring(duration: 0.4)).combined(with: .scale))
            } else {
                magSafeIndicator
                    .transition(.blurAndFade.animation(.spring(duration: 0.4)).combined(with: .scale))
                    .padding(.trailing, 5)
            }
        }
        .padding(.top, 30)
        .padding(.leading, 40)
        .padding(.trailing, 35)
        .onAppear {
            showBatteryIndicator = true
            changeBatteryIndicator = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                if showBatteryIndicator {
                    withAnimation(.spring(duration: 0.4)) { showBatteryIndicator = false }
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                if changeBatteryIndicator {
                    withAnimation(.spring(duration: 0.2)) { changeBatteryIndicator = false }
                }
            }
        }
    }

    private func batteryIndicator(_ color: Color) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 30)
                .fill(color.opacity(0.2))
                .frame(width: 75, height: 45)

            HStack(spacing: 2) {
                RoundedRectangle(cornerRadius: 10)
                    .fill(color.opacity(0.4))
                    .frame(width: 44, height: 24)
                    .overlay(
                        RoundedRectangle(cornerRadius: 4)
                            .fill(color.gradient)
                            .frame(width: 34, height: 14)
                            .opacity(pulse ? 1 : 0.4)
                            .onAppear { startPulse() }
                    )
                RoundedRectangle(cornerRadius: 10)
                    .fill(color.opacity(0.4))
                    .frame(width: 3, height: 8)
            }
        }
    }

    private var magSafeIndicator: some View {
        HStack(spacing: 0) {
            Rectangle()
                .fill(.gray.opacity(0.15))
                .frame(width: 30, height: 6)

            ZStack {
                RoundedRectangle(cornerRadius: 2)
                    .fill(.gray.opacity(0.2).gradient)
                    .frame(width: 35, height: 45)
                Circle()
                    .fill(changeBatteryIndicator ? .orange : .green)
                    .shadow(color: changeBatteryIndicator ? .orange : .green, radius: 5)
                    .frame(width: 5, height: 5)
            }

            Rectangle()
                .fill(.white.opacity(0.4))
                .frame(width: 3, height: 35)
        }
    }

    private func startPulse() {
        pulse = false
        withAnimation(.easeInOut(duration: 1).repeatForever(autoreverses: true)) {
            pulse = true
        }
    }
}

// MARK: Grabación y hotspot

/// `ScreenRecordingView` de DynamicNotch: el punto rojo que late y, con el timer, el tiempo.
struct ScreenRecordingNotchView: View {
    let since: Date
    let style: ScreenRecordingStyle
    @State private var isBlinking = false

    var body: some View {
        DynamicCompactLayout(leadingPadding: 16, trailingPadding: 16) {
            Circle()
                .fill(Color.red)
                .frame(width: 14, height: 14)
                .opacity(isBlinking ? 0.5 : 1)
        } trailing: {
            if style == .timer {
                TimelineView(.periodic(from: since, by: 1)) { context in
                    Text(Self.elapsed(from: since, to: context.date))
                        .font(.system(size: 14, design: .rounded))
                        .foregroundStyle(.red)
                        .monospacedDigit()
                }
            }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1).repeatForever(autoreverses: true)) {
                isBlinking = true
            }
        }
        .onDisappear { isBlinking = false }
    }

    /// Como `formattedDuration` de DynamicNotch: 0:42 → «00:42»; 1 h 3 min → «1:03:00».
    static func elapsed(from start: Date, to now: Date) -> String {
        let total = max(0, Int(now.timeIntervalSince(start)))
        let hours = total / 3600, minutes = total / 60 % 60, seconds = total % 60
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, seconds)
            : String(format: "%02d:%02d", minutes, seconds)
    }
}

/// `HotspotActiveNotchView` de DynamicNotch.
struct HotspotActiveNotchView: View {
    let style: HotspotStyle
    var batteryLevel: Int?

    private var level: Int { max(0, min(100, batteryLevel ?? 100)) }

    private var tint: Color {
        if level < 20 { return .red }
        if level < 50 { return .yellow }
        return .green
    }

    var body: some View {
        DynamicCompactLayout(leadingPadding: 14, trailingPadding: 14) {
            Image(systemName: "personalhotspot")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.green)
        } trailing: {
            switch style {
            case .minimal:
                EmptyView()
            case .detailed:
                Text("On.")
                    .foregroundStyle(.green)
            case .battery:
                Text("\(level)%")
                    .foregroundStyle(tint.gradient)
            }
        }
        .font(.system(size: 14))
    }
}

// MARK: Audífonos

/// La batería de los audífonos en verde, amarillo o rojo (DynamicNotch).
private func headphonesTint(_ level: Int) -> Color {
    if level < 20 { return .red }
    if level < 50 { return .yellow }
    return .green
}

/// `BluetoothCompactNotchView` de DynamicNotch, con la foto del modelo (de macOS) en vez del SF Symbol.
struct HeadphonesCompactNotchView: View {
    let notice: HeadphonesNotice

    /// Lo que cabe la foto en el ala izquierda sin meterse bajo el notch físico: el notch crece 95 pt
    /// (la mitad a cada lado), menos el margen de 13 y 4 de aire.
    private let wingWidth: CGFloat = 95 / 2 - 13 - 4

    var body: some View {
        DynamicCompactLayout(leadingPadding: 13, trailingPadding: 14) {
            HeadphonesArtworkView(device: notice.device, size: 22, symbolSize: 18, maxWidth: wingWidth)
        } trailing: {
            switch notice.batteryStyle {
            case .circle:
                HeadphonesBatteryRing(level: notice.device.battery, size: 18, lineWidth: 3)
            case .percent:
                if let level = notice.device.battery.map({ max(0, min(100, $0)) }) {
                    // Como el porcentaje del volumen y el brillo en LARP mode (NotchPeekView).
                    Text("\(level)%")
                        .font(.system(size: 14, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(headphonesTint(level))
                        .lineLimit(1)
                        .fixedSize()
                } else {
                    Text("---")
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
        }
        .font(.system(size: 14))
    }
}

/// `BluetoothDetailedNotchView` de DynamicNotch: la foto, «Connected» con el nombre y el anillo grande.
struct HeadphonesDetailedNotchView: View {
    let notice: HeadphonesNotice

    var body: some View {
        HStack(spacing: 16) {
            HeadphonesArtworkView(device: notice.device, size: 40, symbolSize: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text("Connected")
                    .lineLimit(1)
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.4))
                MarqueeText(text: notice.device.name, font: .system(size: 15), width: 130)
                    .foregroundStyle(.white.opacity(0.8))
            }
            Spacer()
            ZStack {
                HeadphonesBatteryRing(level: notice.device.battery, size: 45, lineWidth: 5)
                if let level = notice.device.battery.map({ max(0, min(100, $0)) }) {
                    // La misma letra que el porcentaje en LARP mode (NotchPeekView), al tamaño del anillo.
                    Text("\(level)")
                        .font(.system(size: 16, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(headphonesTint(level))
                }
            }
        }
        .padding(.top, 20)
        .padding(.leading, 38)
        .padding(.trailing, 36)
    }
}

/// La foto que trae macOS de ese modelo y color; si no la tiene, el SF Symbol de DynamicNotch. Entra
/// con un pequeño salto, un instante después de que el notch empieza a crecer.
struct HeadphonesArtworkView: View {
    let device: HeadphonesActivity
    /// El alto de la foto; las anchas (dos AirPods de lado) pueden ocupar hasta 1,5 veces eso de ancho.
    let size: CGFloat
    let symbolSize: CGFloat
    /// Lo más ancha que puede ser, si hay menos lugar que 1,5 veces el alto.
    var maxWidth: CGFloat = .infinity
    @State private var shown = false

    var body: some View {
        content
            .frame(maxWidth: min(size * 1.5, maxWidth), maxHeight: size)
            .fixedSize(horizontal: false, vertical: true)
            .scaleEffect(shown ? 1 : 0.55)
            .blur(radius: shown ? 0 : 4)
            .onAppear {
                withAnimation(.spring(response: 0.45, dampingFraction: 0.62).delay(0.12)) { shown = true }
            }
    }

    @ViewBuilder
    private var content: some View {
        if let id = device.productID, let artwork = HeadphoneArtwork.image(productID: id, colorID: device.colorID) {
            Image(nsImage: artwork.image)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                // Unos audífonos negros sobre el notch negro: una luz detrás para que se vean.
                .shadow(color: .white.opacity(artwork.isDark ? 0.45 : 0), radius: size * 0.12)
        } else {
            Image(systemName: device.symbol)
                .font(.system(size: symbolSize))
                .foregroundStyle(.white)
        }
    }
}

/// `BluetoothBatteryIndicatorView` + `CircleIndicatorView` de DynamicNotch. El anillo se llena al entrar.
struct HeadphonesBatteryRing: View {
    let level: Int?
    let size: CGFloat
    let lineWidth: CGFloat
    @State private var filled = false

    var body: some View {
        if let level = level.map({ max(0, min(100, $0)) }) {
            let tint = headphonesTint(level)
            ZStack {
                Circle()
                    .stroke(tint.opacity(0.2), lineWidth: lineWidth)
                // El brillo de DynamicNotch, solo en el anillo grande: en el chico (18 pt) el `.shadow`, y
                // también un `.blur`, se recortaban en un cuadrado verdoso alrededor del anillo.
                arc(level, tint: tint)
                    .shadow(color: size >= 30 ? tint.opacity(0.35) : .clear, radius: 5)
            }
            .frame(width: size, height: size)
            .onAppear {
                withAnimation(.spring(response: 0.9, dampingFraction: 1).delay(0.25)) { filled = true }
            }
        } else {
            Text("---")
                .foregroundStyle(.white.opacity(0.6))
        }
    }

    private func arc(_ level: Int, tint: Color) -> some View {
        Circle()
            .trim(from: 0, to: filled ? CGFloat(level) / 100 : 0)
            .stroke(tint.gradient, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
            .rotationEffect(.degrees(-90))
    }
}

/// Un texto que, si no cabe, se desliza de lado a lado (como `MarqueeText` de DynamicNotch).
struct MarqueeText: View {
    let text: String
    let font: Font
    let width: CGFloat
    @State private var textWidth: CGFloat = 0
    @State private var scrolled = false

    var body: some View {
        let overflow = max(0, textWidth - width)
        Text(text)
            .font(font)
            .lineLimit(1)
            .fixedSize()
            .background {
                GeometryReader { geo in
                    Color.clear.onAppear { textWidth = geo.size.width }
                }
            }
            .offset(x: scrolled ? -overflow : 0)
            .frame(width: width, alignment: .leading)
            .clipped()
            .mask {
                LinearGradient(stops: [.init(color: overflow > 0 ? .clear : .black, location: 0),
                                       .init(color: .black, location: 0.06),
                                       .init(color: .black, location: 0.94),
                                       .init(color: overflow > 0 ? .clear : .black, location: 1)],
                               startPoint: .leading, endPoint: .trailing)
            }
            .onChange(of: textWidth) { _, _ in
                guard overflow > 0 else { return }
                // Espera un momento, va hasta el final y vuelve.
                withAnimation(.linear(duration: Double(overflow) / 30).delay(0.8).repeatForever(autoreverses: true)) {
                    scrolled = true
                }
            }
    }
}

// MARK: Face ID

/// `FaceIDNotchView` de DynamicNotch: la cara grande en el centro del notch crecido.
struct FaceIDNotchView: View {
    let presentation: FaceIDPresentation

    var body: some View {
        VStack {
            FaceIDScanGlyph(media: presentation.media, tint: presentation.tint)
                .frame(width: 110, height: 110)
                .padding(.top, 10)
        }
    }
}

/// `LockScreenNotchView` de DynamicNotch (Compact in Lock): el candado a la izquierda todo el
/// bloqueo; al escanear crece y sale la cara a la derecha.
struct LockScreenFaceIDNotchView: View {
    let presentation: FaceIDPresentation

    var body: some View {
        let active = presentation.isCompactScanning
        DynamicCompactLayout(leadingPadding: active ? 19 : 14, trailingPadding: 14) {
            Image(systemName: presentation.phase == .matched ? "lock.open.fill" : "lock.fill")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(.white)
                .scaleEffect(active ? 1.4 : 1.0)
        } trailing: {
            if active {
                FaceIDScanGlyph(media: presentation.media, tint: presentation.tint)
                    .frame(width: 32, height: 32)
            }
        }
        .animation(.snappy(duration: 0.25), value: [presentation.phase == .matched, active])
    }
}

/// Lo que muestra la cara de Face ID (`ScanMedia` de DynamicNotch).
enum FaceIDScanMedia: Equatable {
    case idle, scanning, success, failure
}

/// La animación de Face ID de DynamicNotch, dibujada. Allá son los videos de Apple; aquí se dibuja
/// lo mismo cuadro a cuadro: la cara que mira alrededor; al reconocerte, las esquinas se cierran en
/// un círculo, giran unos anillos y se dibuja el check; si no, los anillos vuelven a ser la cara,
/// apagada, que niega con la cabeza.
struct FaceIDScanGlyph: View {
    let media: FaceIDScanMedia
    var tint: Color = .green

    @State private var shown: FaceIDScanMedia?
    @State private var start = Date()

    var body: some View {
        TimelineView(.animation) { context in
            let time = context.date.timeIntervalSince(start)
            Canvas { graphics, size in
                FaceIDDrawing.draw(in: &graphics, size: size, media: shown ?? media, time: time, tint: tint)
            }
        }
        .onAppear {
            shown = media
            start = Date()
        }
        .onChange(of: media) { _, new in
            let looping: [FaceIDScanMedia] = [.idle, .scanning]
            // Mismo video (DynamicNotch): de reposo a escaneando sigue sin cortarse.
            if let shown, looping.contains(shown), looping.contains(new) {
                self.shown = new
                return
            }
            // Después de reconocerte no vuelve a la cara mientras se cierra.
            if shown == .success, new == .idle { return }
            shown = new
            start = Date()
        }
    }
}

enum FaceIDDrawing {
    static func draw(in graphics: inout GraphicsContext, size: CGSize, media: FaceIDScanMedia,
                     time: TimeInterval, tint: Color) {
        let side = min(size.width, size.height)
        // El dibujo ocupa ~78 % del cuadro, como en el video.
        let box = CGRect(x: (size.width - side * 0.78) / 2, y: (size.height - side * 0.78) / 2,
                         width: side * 0.78, height: side * 0.78)
        let line = side * 0.06

        switch media {
        case .idle, .scanning:
            face(in: &graphics, box: box, line: line, morph: 0, features: 1, look: look(time), color: tint)

        case .success, .failure:
            // Los primeros 0,68 s son iguales: las esquinas se cierran y giran los anillos.
            if time < 0.17 {
                face(in: &graphics, box: box, line: line, morph: ease(time / 0.17),
                     features: max(0, 1 - time / 0.12) * 0.6, look: .zero, color: tint)
            } else if time < 0.3 {
                face(in: &graphics, box: box, line: line, morph: 1, features: 0, look: .zero, color: tint)
            } else if time < 0.68 {
                rings(in: &graphics, box: box, line: line, progress: (time - 0.3) / 0.38, color: tint)
            } else if media == .success {
                let scale = 1 + 0.05 * (1 - ease((time - 0.68) / 0.12))
                let inset = box.width * (1 - scale) / 2
                face(in: &graphics, box: box.insetBy(dx: inset, dy: inset), line: line, morph: 1, features: 0,
                     look: .zero, color: tint)
                let check = min(1, max(0, (time - 0.8) / 0.18))
                if check > 0 {
                    checkmark(in: &graphics, size: size, line: line, progress: easeOut(check), color: tint)
                }
            } else {
                // Falló: el círculo vuelve a ser la cara, apagada, y niega con la cabeza.
                let back = ease((time - 0.68) / 0.17)
                let shakeTime = time - 0.85
                var offset: CGFloat = 0
                if shakeTime > 0, shakeTime < 0.65 {
                    offset = box.width * 0.08 * CGFloat(sin(shakeTime * 2 * .pi * 4.5) * (1 - shakeTime / 0.65))
                }
                face(in: &graphics, box: box.offsetBy(dx: offset, dy: 0), line: line, morph: 1 - back,
                     features: back, look: .zero, color: tint.opacity(1 - 0.6 * back))
            }
        }
    }

    /// Hacia dónde mira la cara en reposo: los ojos, la nariz y la boca se mueven un poco.
    private static func look(_ time: TimeInterval) -> CGPoint {
        CGPoint(x: 0.05 * sin(time * 2 * .pi / 3.0) + 0.015 * sin(time * 2 * .pi * 0.9),
                y: 0.02 * sin(time * 2 * .pi / 2.2))
    }

    /// La cara de Face ID. `morph`: 0 son las cuatro esquinas; 1, un círculo cerrado.
    private static func face(in graphics: inout GraphicsContext, box: CGRect, line: CGFloat, morph: Double,
                             features: Double, look: CGPoint, color: Color) {
        let side = box.width
        let radius = side * (0.25 + 0.25 * morph)
        let straight = side / 2 - radius
        let tail = straight * (morph + (1 - morph) * 0.5)
        let x0 = box.minX, y0 = box.minY, x1 = box.maxX, y1 = box.maxY

        var corners = Path()
        // Arriba a la izquierda, arriba a la derecha, abajo a la derecha, abajo a la izquierda.
        corners.move(to: CGPoint(x: x0, y: y0 + radius + tail))
        corners.addRelativeArc(center: CGPoint(x: x0 + radius, y: y0 + radius), radius: radius,
                               startAngle: .degrees(180), delta: .degrees(90))
        corners.addLine(to: CGPoint(x: x0 + radius + tail, y: y0))
        corners.move(to: CGPoint(x: x1 - radius - tail, y: y0))
        corners.addRelativeArc(center: CGPoint(x: x1 - radius, y: y0 + radius), radius: radius,
                               startAngle: .degrees(270), delta: .degrees(90))
        corners.addLine(to: CGPoint(x: x1, y: y0 + radius + tail))
        corners.move(to: CGPoint(x: x1, y: y1 - radius - tail))
        corners.addRelativeArc(center: CGPoint(x: x1 - radius, y: y1 - radius), radius: radius,
                               startAngle: .degrees(0), delta: .degrees(90))
        corners.addLine(to: CGPoint(x: x1 - radius - tail, y: y1))
        corners.move(to: CGPoint(x: x0 + radius + tail, y: y1))
        corners.addRelativeArc(center: CGPoint(x: x0 + radius, y: y1 - radius), radius: radius,
                               startAngle: .degrees(90), delta: .degrees(90))
        corners.addLine(to: CGPoint(x: x0, y: y1 - radius - tail))

        let style = StrokeStyle(lineWidth: line, lineCap: .round, lineJoin: .round)
        graphics.stroke(corners, with: .color(color), style: style)

        guard features > 0 else { return }
        func point(_ x: Double, _ y: Double, parallax: Double = 1) -> CGPoint {
            CGPoint(x: x0 + side * (x + look.x * parallax), y: y0 + side * (y + look.y * parallax))
        }
        var face = Path()
        // Ojos.
        face.move(to: point(0.32, 0.31))
        face.addLine(to: point(0.32, 0.42))
        face.move(to: point(0.68, 0.31))
        face.addLine(to: point(0.68, 0.42))
        // Nariz: baja inclinada y dobla a la derecha.
        face.move(to: point(0.535, 0.31, parallax: 1.3))
        face.addLine(to: point(0.475, 0.57, parallax: 1.3))
        face.addLine(to: point(0.545, 0.57, parallax: 1.3))
        // Sonrisa.
        face.move(to: point(0.30, 0.69, parallax: 0.9))
        face.addQuadCurve(to: point(0.70, 0.69, parallax: 0.9), control: point(0.50, 0.81, parallax: 0.9))

        var featuresContext = graphics
        featuresContext.opacity = features
        featuresContext.stroke(face, with: .color(color), style: style)
    }

    /// Los anillos que giran como una esfera, con estela, y se asientan en el círculo.
    private static func rings(in graphics: inout GraphicsContext, box: CGRect, line: CGFloat, progress: Double,
                              color: Color) {
        let center = CGPoint(x: box.midX, y: box.midY)
        let radius = box.width / 2
        let settle = smoothstep(0.72, 1, progress)
        let circle = Path(ellipseIn: box)

        // El resplandor de la esfera.
        var glow = graphics
        glow.addFilter(.blur(radius: line * 2))
        glow.opacity = 0.1 * (1 - settle)
        glow.fill(circle, with: .color(color))

        let tilts: [Double] = [-25, 80, 8]
        let phases: [Double] = [0, 0.9, 1.9]
        let spin = progress * .pi * 2.2
        let unit = Path(ellipseIn: CGRect(x: -radius, y: -radius, width: 2 * radius, height: 2 * radius))
        for index in 0..<3 {
            for trail in (0..<5).reversed() {
                let angle = phases[index] + spin - Double(trail) * 0.14
                let squash = settle + (1 - settle) * abs(cos(angle))
                let tilt = (tilts[index] + progress * 40) * (1 - settle)
                let transform = CGAffineTransform(translationX: center.x, y: center.y)
                    .rotated(by: tilt * .pi / 180)
                    .scaledBy(x: max(0.04, squash), y: 1)
                var layer = graphics
                if trail > 0 { layer.addFilter(.blur(radius: line * 0.6 * Double(trail))) }
                layer.opacity = trail == 0 ? 0.85 : 0.35 * (1 - Double(trail) / 5)
                layer.stroke(unit.applying(transform), with: .color(color), lineWidth: line * (trail == 0 ? 1 : 1.4))
            }
        }
        var outline = graphics
        outline.opacity = 0.25 + 0.75 * settle
        outline.stroke(circle, with: .color(color), lineWidth: line)
    }

    /// El check (`FaceIDCheckmarkShape` de DynamicNotch), dibujándose.
    private static func checkmark(in graphics: inout GraphicsContext, size: CGSize, line: CGFloat, progress: Double,
                                  color: Color) {
        var path = Path()
        path.move(to: CGPoint(x: size.width * 0.336, y: size.height * 0.512))
        path.addLine(to: CGPoint(x: size.width * 0.463, y: size.height * 0.648))
        path.addLine(to: CGPoint(x: size.width * 0.676, y: size.height * 0.405))
        graphics.stroke(path.trimmedPath(from: 0, to: progress), with: .color(color),
                        style: StrokeStyle(lineWidth: line, lineCap: .round, lineJoin: .round))
    }

    private static func ease(_ t: Double) -> Double {
        let t = min(1, max(0, t))
        return t * t * (3 - 2 * t)
    }

    private static func easeOut(_ t: Double) -> Double {
        let t = min(1, max(0, t))
        return 1 - (1 - t) * (1 - t)
    }

    private static func smoothstep(_ a: Double, _ b: Double, _ x: Double) -> Double {
        ease((x - a) / (b - a))
    }
}
