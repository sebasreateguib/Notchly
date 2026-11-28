import SwiftUI

/// Música con el notch cerrado: carátula en el ala izquierda y visualizador en la derecha.
/// Ocupa todo el cuerpo del notch; el centro queda vacío porque ahí está el notch físico.
struct MusicPeekView: View {
    let music: MusicService

    var body: some View {
        HStack {
            ArtworkView(image: music.artwork, cornerRadius: 5)
                .frame(width: 20, height: 20)
            Spacer()
            MusicVisualizer(isPlaying: music.nowPlaying?.isPlaying == true, color: music.accentColor)
                .frame(width: MusicVisualizer.width, height: 14)
                .frame(width: 20)  // mismo ancho que la carátula, así queda centrado en el ala
        }
        // Centra la carátula y el visualizador dentro de cada ala.
        .padding(.horizontal, (NotchGeometry.peekWingWidth - 20) / 2)
    }
}

/// Carátula con esquinas redondeadas, o un marcador si todavía no llegó.
struct ArtworkView: View {
    let image: NSImage?
    let cornerRadius: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(.white.opacity(0.1))
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .transition(.opacity)
            } else {
                Image(systemName: "music.note")
                    .foregroundStyle(.white.opacity(0.5))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .animation(.smooth(duration: 0.3), value: image)
    }
}
