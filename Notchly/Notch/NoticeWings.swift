import SwiftUI

/// Con light mode, lo que dice un aviso de un instante: un icono a la izquierda y una palabra a la
/// derecha, en alas tan angostas como las del volumen. Entra enfocándose mientras la forma crece.
struct NoticeWings: View {
    let level: NotchLevel
    let wingWidth: CGFloat

    @State private var isShown = false
    private static let green = Color(red: 0.25, green: 0.84, blue: 0.5)

    var body: some View {
        HStack(spacing: 0) {
            leading
                .frame(width: wingWidth)
            Spacer(minLength: 0)
            Text(word)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(wordColor)
                .lineLimit(1)
                .fixedSize()
                .frame(width: wingWidth)
                // Un poco hacia adentro, para que no quede pegada a la esquina.
                .offset(x: -3)
        }
        .opacity(isShown ? 1 : 0)
        .blur(radius: isShown ? 0 : 5)
        .task {
            try? await Task.sleep(for: .milliseconds(160))
            withAnimation(.easeOut(duration: 0.22)) { isShown = true }
        }
    }

    @ViewBuilder
    private var leading: some View {
        if let image = level.image {
            // Una imagen copiada o pegada: su miniatura en lugar del icono.
            ArtworkView(image: image, cornerRadius: 4)
                .frame(width: 20, height: 20)
        } else if level.kind == .capsLock {
            Text("AB")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(level.value > 0 ? Self.green : .white.opacity(0.45))
        } else {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(level.kind == .volume ? 0.6 : 0.95))
        }
    }

    private var symbol: String {
        switch level.kind {
        case .copiedText, .copiedImage: "square.on.square"
        case .pasted: "arrow.right.doc.on.clipboard"
        case .shiftKey: "shift"
        default: "speaker.slash"
        }
    }

    private var word: String {
        switch level.kind {
        case .capsLock: level.value > 0 ? "On" : "Off"
        case .copiedText, .copiedImage: "Copied"
        case .pasted: "Pasted"
        case .shiftKey: "Shift"
        default: "Muted"
        }
    }

    private var wordColor: Color {
        guard level.kind == .capsLock else { return .white.opacity(0.95) }
        return level.value > 0 ? Self.green : .white.opacity(0.5)
    }
}
