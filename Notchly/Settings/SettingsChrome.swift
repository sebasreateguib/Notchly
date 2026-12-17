import SwiftUI

// Las piezas del panel de Ajustes: colores, filas de la barra lateral y botones.
// Adaptadas de Codenotch (MIT, © 2026 Vinz): ver ThirdPartyLicenses/Codenotch-MIT.txt.

/// Casi negro y plano: el panel un tono más oscuro que la barra lateral, líneas finas en vez de sombras
/// y blanco con distintas opacidades para el texto.
enum SettingsPalette {
    static let window = Color(red: 0.055, green: 0.055, blue: 0.063)
    static let sidebar = Color(red: 0.086, green: 0.086, blue: 0.094)
    static let hairline = Color.white.opacity(0.07)
    static let edge = Color.white.opacity(0.09)
    static let selected = Color.white.opacity(0.10)
    static let hovered = Color.white.opacity(0.05)
    static let red = Color(red: 1, green: 0.42, blue: 0.4)
}

// MARK: - Barra lateral

/// Una fila: símbolo blanco y nombre. La elegida lleva una pastilla gris que se desliza desde la anterior.
struct SettingsSidebarRow: View {
    let pane: SettingsPane
    let isSelected: Bool
    /// Compartido por todas las filas, para que la pastilla sea una sola.
    let selectionSpace: Namespace.ID
    let isMini: Bool
    let select: () -> Void

    @State private var isHovered = false
    /// Sube cada vez que se elige la fila, para que el icono rebote una vez.
    @State private var bounce = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let pill = RoundedRectangle(cornerRadius: 8, style: .continuous)

    var body: some View {
        Button(action: select) {
            Group {
                if isMini {
                    icon.frame(width: 44, height: 32)
                } else {
                    HStack(spacing: 10) {
                        icon
                        Text(pane.title)
                            .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                            .foregroundStyle(.white.opacity(isSelected ? 0.95 : isHovered ? 0.92 : 0.78))
                            .lineLimit(1)
                        Spacer(minLength: 4)
                    }
                    .padding(.leading, 10)
                    .padding(.trailing, 8)
                    .padding(.vertical, 6)
                }
            }
            .background { background }
            .contentShape(Self.pill)
        }
        .buttonStyle(SettingsPressStyle(scale: 0.97))
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.14)) { isHovered = hovering }
        }
        .onChange(of: isSelected) { _, selected in
            if selected { bounce += 1 }
        }
        .help(isMini ? Text(pane.title) : Text(verbatim: ""))
        .accessibilityLabel(Text(pane.title))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var icon: some View {
        Image(systemName: pane.systemImage)
            .font(.system(size: 13))
            .symbolEffect(.bounce, value: bounce)
            .frame(width: 18)
            .foregroundStyle(.white.opacity(isSelected ? 0.95 : isHovered ? 0.85 : 0.6))
            .offset(x: isHovered && !isSelected && !reduceMotion ? 1.5 : 0)
    }

    private var background: some View {
        ZStack {
            if isHovered && !isSelected {
                Self.pill.fill(SettingsPalette.hovered).transition(.opacity)
            }
            if isSelected {
                Self.pill
                    .fill(SettingsPalette.selected)
                    .overlay {
                        // Un filo iluminado desde arriba, para que se vea en relieve.
                        Self.pill.strokeBorder(LinearGradient(colors: [.white.opacity(0.10), .white.opacity(0.02)],
                                                              startPoint: .top, endPoint: .bottom),
                                               lineWidth: 0.5)
                    }
                    .matchedGeometryEffect(id: "selection", in: selectionSpace)
            }
        }
    }
}

/// Salir, al pie de la barra lateral: apagado, y rojo solo con el puntero encima.
struct SettingsQuitRow: View {
    let isMini: Bool
    @State private var isHovered = false

    var body: some View {
        Button { NSApp.terminate(nil) } label: {
            Group {
                if isMini {
                    Image(systemName: "power")
                        .font(.system(size: 13))
                        .frame(width: 44, height: 32)
                } else {
                    HStack(spacing: 10) {
                        Image(systemName: "power")
                            .font(.system(size: 12))
                            .frame(width: 18)
                        Text("Quit Notchly")
                            .font(.system(size: 13))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .foregroundStyle(isHovered ? SettingsPalette.red : .white.opacity(0.55))
            .background {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isHovered ? SettingsPalette.hovered : .clear)
            }
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(SettingsPressStyle())
        .help("Quit Notchly")
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.14)) { isHovered = hovering }
        }
    }
}

// MARK: - Botones

/// Se hunde al apretar y vuelve con un resorte.
struct SettingsPressStyle: ButtonStyle {
    var scale: CGFloat = 0.94

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// Los botones de las secciones: una pastilla oscura que se aclara con el puntero encima.
struct SettingsButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        SettingsButtonBody(configuration: configuration)
    }
}

private struct SettingsButtonBody: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(configuration.role == .destructive ? SettingsPalette.red : .white.opacity(isHovered ? 1 : 0.9))
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(Capsule().fill(.white.opacity(configuration.isPressed ? 0.20 : isHovered ? 0.14 : 0.08)))
            .overlay {
                Capsule().strokeBorder(.white.opacity(isHovered ? 0.16 : 0.09), lineWidth: 1)
            }
            .contentShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(isEnabled ? 1 : 0.4)
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering && isEnabled }
            }
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

// MARK: - Cambio de sección

/// La sección que se va se desenfoca mientras la nueva se enfoca.
private struct BlurFade: ViewModifier {
    let radius: CGFloat
    let opacity: Double

    func body(content: Content) -> some View {
        content.blur(radius: radius).opacity(opacity)
    }
}

extension AnyTransition {
    static var settingsBlurFade: AnyTransition {
        .modifier(active: BlurFade(radius: 10, opacity: 0), identity: BlurFade(radius: 0, opacity: 1))
    }
}
