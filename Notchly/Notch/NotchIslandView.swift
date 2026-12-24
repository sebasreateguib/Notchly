import SwiftUI

/// Sin light mode, lo que el notch cerrado muestra al estilo Dynamic Island: la cápsula compacta
/// (carga, batería, Caps Lock, copiado y la descarga en curso) y la tarjeta del archivo que terminó
/// de bajar. El volumen, el brillo y la luz del teclado van en NotchSystemHUDView.
enum NotchIsland: Equatable {
    case level(NotchLevel)
    case downloading(DownloadActivity)
    case downloaded(FinishedDownload)
    /// La bienvenida al abrir la app; sale en los dos modos.
    case welcome
    /// El límite de la sesión de un agente pasó el 80 %, el 90 % o se acabó; sale en los dos modos.
    case usageLimit(UsageLimitNotice)
    /// Batería baja o llena, como tarjeta o cápsula (BatteryNoticeView); sale en los dos modos.
    case battery(BatteryNotice)
    /// Face ID en la pantalla bloqueada; sale en los dos modos.
    case faceID(FaceIDPresentation)
    /// Algo graba la pantalla; sale en los dos modos.
    case recording(since: Date, style: ScreenRecordingStyle)
    /// Conectada al hotspot de un iPhone; sale en los dos modos.
    case hotspot(style: HotspotStyle, battery: Int?)
    /// Se conectaron unos audífonos Bluetooth; sale en los dos modos.
    case headphones(HeadphonesNotice)
    /// Estás dictando; sale en los dos modos.
    case dictation(DictationPhase)
    // Batería, Face ID, grabación, hotspot y audífonos vienen de DynamicNotch y se dibujan como allá (SystemActivityViews.swift);
    // el dictado es propio, con la misma forma y animación.

    /// Cambia cuando cambia el tipo de contenido: ahí el viejo se desvanece y entra el nuevo. Dentro
    /// del mismo tipo, solo cambian los números y la barra.
    var key: String {
        switch self {
        case .level: "level"
        case .downloading: "downloading"
        case .downloaded: "downloaded"
        case .welcome: "welcome"
        case .usageLimit: "usageLimit"
        case .battery(let notice): "battery-\(notice.kind)-\(notice.style.rawValue)"
        case .faceID(let face): "faceID-\(face.style.rawValue)"
        case .recording(_, let style): "recording-\(style.rawValue)"
        case .hotspot(let style, _): "hotspot-\(style.rawValue)"
        case .headphones(let notice):
            "headphones-\(notice.device.name)-\(notice.style.rawValue)-\(notice.batteryStyle.rawValue)"
        case .dictation: "dictation"
        }
    }

    var isCard: Bool {
        switch self {
        case .downloaded, .welcome, .usageLimit: true
        default: false
        }
    }

    /// Tamaño del cuerpo del notch con esta cápsula o tarjeta.
    func size(notch: CGSize) -> CGSize {
        switch self {
        case .welcome:
            NotchGeometry.welcomeCardSize(notch: notch)
        case .usageLimit:
            NotchGeometry.usageCardSize(notch: notch)
        case .battery, .faceID, .recording, .hotspot, .headphones, .dictation:
            dynamicNotchBodySize(notch: notch)
        case .downloaded:
            NotchGeometry.islandCardSize(notch: notch)
        case .level, .downloading:
            CGSize(width: NotchGeometry.islandCompactWidth(notch: notch), height: notch.height)
        }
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
        case .welcome:
            // Centrada en toda la tarjeta (con el notch físico incluido), no solo en lo que cuelga debajo.
            WelcomeCardView()
                .frame(width: NotchGeometry.welcomeCardWidth,
                       height: NotchGeometry.welcomeCardSize(notch: notchSize).height)
        case .usageLimit(let notice):
            UsageLimitCardView(notice: notice)
                .frame(width: NotchGeometry.usageCardSize(notch: notchSize).width,
                       height: NotchGeometry.islandCardHeight)
                .padding(.top, notchSize.height - 4)
        case .battery, .faceID, .recording, .hotspot, .headphones, .dictation:
            // Van en su propia capa, con la transición de DynamicNotch (NotchContainerView).
            EmptyView()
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
                .font(.system(size: 13, weight: .bold))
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
                .font(.system(size: 12, weight: .bold))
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
                AwakeTimeline { date in
                    arc(0.25)
                        .rotationEffect(.degrees(date.timeIntervalSinceReferenceDate * 360))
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

// MARK: - Límite de uso

/// El límite de la sesión (5 h) de un agente se está acabando, se acabó o, después de acabarse, se
/// reinició y ya se puede volver a usar (UsageLimitMonitor).
struct UsageLimitNotice: Equatable {
    let agent: AgentKind
    /// 0–100: lo usado de la ventana.
    let usedPercent: Double
    let resetsAt: Date?
    /// Cuánto dura la ventana ("5h").
    let windowLabel: String
    /// El límite se había acabado y ya se reinició: «Claude is back».
    var isBack = false

    /// El aviso de vuelta: la ventana nueva, sin usar.
    static func back(_ agent: AgentKind, windowLabel: String) -> UsageLimitNotice {
        UsageLimitNotice(agent: agent, usedPercent: 0, resetsAt: nil, windowLabel: windowLabel, isBack: true)
    }

    var isExhausted: Bool { !isBack && usedPercent >= 100 }
    /// Lo que queda, redondeado hacia abajo: con 99,6 % usado no se promete un 1 % que no hay.
    var leftPercent: Int { max(0, 100 - Int(usedPercent.rounded(.up))) }

    /// Amarillo hasta el 90 %, naranja desde ahí y rojo cuando se acabó. De vuelta, verde.
    var tint: Color {
        isBack ? Color(red: 0.3, green: 0.86, blue: 0.46)
            : isExhausted ? Color(red: 1, green: 0.3, blue: 0.26)
            : usedPercent >= 90 ? Color(red: 1, green: 0.58, blue: 0.2) : Color(red: 1, green: 0.8, blue: 0.25)
    }

    var title: String {
        isBack ? "\(agent.displayName) is back"
            : isExhausted ? "\(agent.displayName) limit reached" : "\(leftPercent)% left on \(agent.displayName)"
    }

    /// Cuándo vuelve: «Resets in 1h 12m · 5-hour limit» o, agotado, «Back at 3:40 PM · in 52m».
    func detail(now: Date = .now) -> String {
        let window = windowLabel == "5h" ? "5-hour limit" : "\(windowLabel) limit"
        if isBack { return "Your \(window) just reset" }
        guard let resetsAt, resetsAt > now else {
            return isExhausted ? "Your \(window) is used up" : "\(Int(usedPercent.rounded()))% of your \(window) used"
        }
        let wait = Self.duration(resetsAt.timeIntervalSince(now))
        if isExhausted {
            return "Back at \(resetsAt.formatted(date: .omitted, time: .shortened)) · in \(wait)"
        }
        return "Resets in \(wait) · \(window)"
    }

    /// 4 320 s → «1h 12m»; 3 120 s → «52m»; menos de un minuto → «<1m».
    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded(.up))
        guard minutes >= 1 else { return "<1m" }
        let hours = minutes / 60, rest = minutes % 60
        if hours == 0 { return "\(rest)m" }
        return rest == 0 ? "\(hours)h" : "\(hours)h \(rest)m"
    }
}

/// La tarjeta: el agente, cuánto queda y cuándo se reinicia, con un anillo de lo usado que se llena.
private struct UsageLimitCardView: View {
    let notice: UsageLimitNotice
    @State private var filled = false

    private static let ringWidth: CGFloat = 3

    var body: some View {
        HStack(spacing: 12) {
            AgentGlyph(agent: notice.agent, state: notice.isBack ? .done : notice.isExhausted ? .error : .waiting,
                       size: 30)
                .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 1) {
                Text(notice.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.95))
                    .lineLimit(1)
                Text(notice.detail())
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.5))
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            ring
        }
        .padding(.horizontal, 18)
        .onAppear {
            withAnimation(.spring(response: 0.9, dampingFraction: 1).delay(0.25)) { filled = true }
        }
    }

    /// Lo usado de la ventana; adentro, lo que queda (o un signo de exclamación si ya no queda nada).
    /// De vuelta, el anillo se llena entero en verde con un check: la ventana está completa otra vez.
    private var ring: some View {
        ZStack {
            Circle()
                .stroke(.white.opacity(0.15), lineWidth: Self.ringWidth)
            Circle()
                .trim(from: 0, to: filled ? (notice.isBack ? 1 : min(1, notice.usedPercent / 100)) : 0)
                .stroke(notice.tint, style: StrokeStyle(lineWidth: Self.ringWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if notice.isBack {
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(notice.tint)
            } else if notice.isExhausted {
                Image(systemName: "exclamationmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(notice.tint)
            } else {
                Text("\(notice.leftPercent)%")
                    .font(.system(size: 10, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(notice.tint)
            }
        }
        .frame(width: 34, height: 34)
    }
}
