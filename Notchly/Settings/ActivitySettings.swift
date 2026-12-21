import SwiftUI

/// Ajustes → Activities: la batería baja y llena, la grabación de pantalla, el hotspot y los audífonos.
struct ActivitySettings: View {
    @AppStorage(NotchSettings.batteryAlertsKey) private var batteryAlerts = NotchSettings.batteryAlertsDefault
    @AppStorage(NotchSettings.lowBatteryStyleKey) private var lowStyle = BatteryAlertStyle.standard.rawValue
    @AppStorage(NotchSettings.lowBatterySoundKey) private var lowSound = NotchSettings.lowBatterySoundDefault
    @AppStorage(NotchSettings.lowBatteryThresholdKey) private var threshold = NotchSettings.lowBatteryThresholdDefault
    @AppStorage(NotchSettings.fullBatteryAlertKey) private var fullAlert = NotchSettings.fullBatteryAlertDefault
    @AppStorage(NotchSettings.fullBatteryStyleKey) private var fullStyle = BatteryAlertStyle.standard.rawValue
    @AppStorage(NotchSettings.screenRecordingKey) private var recording = NotchSettings.screenRecordingDefault
    @AppStorage(NotchSettings.screenRecordingStyleKey) private var recordingStyle = ScreenRecordingStyle.timer.rawValue
    @AppStorage(NotchSettings.hotspotKey) private var hotspot = NotchSettings.hotspotDefault
    @AppStorage(NotchSettings.hotspotStyleKey) private var hotspotStyle = HotspotStyle.minimal.rawValue
    @AppStorage(NotchSettings.headphonesKey) private var headphones = NotchSettings.headphonesDefault
    @AppStorage(NotchSettings.headphonesStyleKey) private var headphonesStyle = HeadphonesStyle.compact.rawValue
    @AppStorage(NotchSettings.headphonesBatteryStyleKey) private var headphonesBattery = HeadphonesBatteryStyle.percent.rawValue

    @AppStorage(NotchSettings.lightModeKey) private var larpMode = NotchSettings.lightModeDefault

    var body: some View {
        Form {
            if larpMode {
                Section {
                    Label("These activities only show with LARP mode off. LARP mode already shows the battery with its wings and light.",
                          systemImage: "info.circle")
                        .foregroundStyle(.secondary)
                }
            }
            Section("Low battery") {
                Toggle(isOn: $batteryAlerts) {
                    Text("Battery warnings")
                    Text("The notch warns you when the battery drops below the threshold, again at 10 %, and when Low Power Mode turns on.")
                }
                StyleTiles(selection: $lowStyle, styles: BatteryAlertStyle.allCases, name: \.name) { style in
                    ActivityNotchPreview(island: .battery(BatteryNotice(kind: .low, fraction: Float(threshold) / 100,
                                                                         style: style, isLowPowerMode: false)))
                }
                .disabled(!batteryAlerts)
                Toggle(isOn: $lowSound) {
                    Text("Low battery sound")
                    Text("Plays a sound with the warning.")
                }
                .disabled(!batteryAlerts)
                LabeledContent {
                    Text("\(threshold) %")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                } label: {
                    Text("Low battery threshold")
                    Text("The battery percentage that triggers the warning.")
                }
                .disabled(!batteryAlerts)
                Slider(value: Binding(get: { Double(threshold) }, set: { threshold = Int($0.rounded()) }),
                       in: 5...50, step: 5)
                    .labelsHidden()
                    .disabled(!batteryAlerts)
            }
            Section("Full battery") {
                Toggle(isOn: $fullAlert) {
                    Text("Full battery")
                    Text("The notch tells you when your Mac is fully charged (100 % on the charger).")
                }
                StyleTiles(selection: $fullStyle, styles: BatteryAlertStyle.allCases, name: \.name) { style in
                    ActivityNotchPreview(island: .battery(BatteryNotice(kind: .full, fraction: 1, style: style,
                                                                         isLowPowerMode: false)))
                }
                .disabled(!fullAlert)
            }
            Section("Screen recording") {
                Toggle(isOn: $recording) {
                    Text("Screen recording")
                    Text("While something records or shares your screen (⇧⌘5, QuickTime, a video call…), the notch grows with a red dot.")
                }
                StyleTiles(selection: $recordingStyle, styles: ScreenRecordingStyle.allCases, name: \.name) { style in
                    ActivityNotchPreview(island: .recording(since: Date().addingTimeInterval(-10), style: style))
                }
                .disabled(!recording)
            }
            Section("Hotspot") {
                Toggle(isOn: $hotspot) {
                    Text("Personal Hotspot")
                    Text("While your Mac uses your iPhone's hotspot, the notch shows it when nothing else is playing. Battery shows the iPhone's battery when macOS knows it.")
                }
                StyleTiles(selection: $hotspotStyle, styles: HotspotStyle.allCases, name: \.name) { style in
                    ActivityNotchPreview(island: .hotspot(style: style, battery: 78))
                }
                .disabled(!hotspot)
            }
            Section("Headphones") {
                Toggle(isOn: $headphones) {
                    Text("Headphones")
                    Text("When AirPods, Beats or other Bluetooth headphones connect, the notch shows them with their battery. AirPods and Beats show the picture macOS has of your model.")
                }
                StyleTiles(selection: $headphonesStyle, styles: HeadphonesStyle.allCases, name: \.name) { style in
                    ActivityNotchPreview(island: .headphones(Self.sampleHeadphones(style: style, battery: batteryStyle)))
                }
                .disabled(!headphones)
                Picker(selection: $headphonesBattery) {
                    ForEach(HeadphonesBatteryStyle.allCases) { Text($0.name).tag($0.rawValue) }
                } label: {
                    Text("Battery")
                    Text("How the compact style shows the battery.")
                }
                .disabled(!headphones || headphonesStyle != HeadphonesStyle.compact.rawValue)
            }
        }
        .formStyle(.grouped)
    }

    private var batteryStyle: HeadphonesBatteryStyle {
        HeadphonesBatteryStyle(rawValue: headphonesBattery) ?? .percent
    }

    private static func sampleHeadphones(style: HeadphonesStyle, battery: HeadphonesBatteryStyle) -> HeadphonesNotice {
        HeadphonesNotice(device: HeadphonesActivity(name: "AirPods Pro", productID: 0x2027, battery: 82, kind: .airpodsPro),
                         style: style, batteryStyle: battery)
    }
}

// MARK: - Selector con vistas previas

/// Una fila de tarjetas, una por estilo, cada una con su vista previa sobre un fondo de pantalla y el
/// nombre debajo. La elegida va con borde azul.
struct StyleTiles<Style: RawRepresentable<String> & Identifiable & Hashable, Preview: View>: View {
    @Binding var selection: String
    let styles: [Style]
    let name: KeyPath<Style, String>
    @ViewBuilder let preview: (Style) -> Preview
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        HStack(spacing: 12) {
            ForEach(styles) { style in
                let selected = style.rawValue == selection
                Button {
                    selection = style.rawValue
                } label: {
                    VStack(spacing: 7) {
                        ZStack {
                            PreviewWallpaper()
                            preview(style)
                        }
                        .frame(height: 92)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(selected ? Color.accentColor : .white.opacity(0.08), lineWidth: selected ? 2.5 : 1)
                        }
                        Text(style[keyPath: name])
                            .font(.system(size: 12, weight: selected ? .semibold : .regular))
                            .foregroundStyle(selected ? Color.accentColor : .secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .opacity(isEnabled ? 1 : 0.5)
        .padding(.vertical, 4)
    }
}

/// Un fondo de pantalla oscuro, azul noche con estrellas, como en DynamicNotch.
private struct PreviewWallpaper: View {
    var body: some View {
        Canvas { context, size in
            var generator = SeededRandom(seed: 7)
            for _ in 0..<40 {
                let point = CGPoint(x: generator.next() * size.width, y: generator.next() * size.height)
                let radius = 0.3 + generator.next() * 0.7
                context.fill(Path(ellipseIn: CGRect(x: point.x, y: point.y, width: radius * 2, height: radius * 2)),
                             with: .color(.white.opacity(0.25 + generator.next() * 0.5)))
            }
        }
        .background(LinearGradient(colors: [Color(red: 0.03, green: 0.06, blue: 0.13), Color(red: 0.07, green: 0.14, blue: 0.28)],
                                   startPoint: .top, endPoint: .bottom))
    }
}

/// Números al azar que siempre salen iguales (las estrellas no cambian de lugar al redibujar).
private struct SeededRandom {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> CGFloat {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return CGFloat(state >> 33) / CGFloat(UInt32.max >> 1)
    }
}

/// La actividad como sale en el notch (con sus medidas de DynamicNotch), en chico, colgando del
/// borde de arriba de la vista previa.
struct ActivityNotchPreview: View {
    let island: NotchIsland
    var notch = CGSize(width: 185, height: 32)

    var body: some View {
        let frame = island.dynamicNotchFrame(notch: notch)
        let shape = NotchShape(topCornerRadius: frame.radii.top, bottomCornerRadius: frame.radii.bottom)
        GeometryReader { geo in
            let scale = min(1, (geo.size.width - 12) / frame.size.width, (geo.size.height - 8) / frame.size.height)
            DynamicActivityView(island: island)
                .frame(width: frame.size.width, height: frame.size.height)
                .background(shape.fill(.black))
                .clipShape(shape)
                .scaleEffect(scale, anchor: .top)
                .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
        }
        .environment(\.colorScheme, .dark)
        .allowsHitTesting(false)
    }
}
