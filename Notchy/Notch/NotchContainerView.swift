import SwiftUI

/// Contenedor del notch: la forma negra animada y el contenido adentro.
/// Ocupa toda la ventana fija, pero solo la forma recibe el hover.
struct NotchContainerView: View {
    let model: NotchViewModel
    @AppStorage(NotchSettings.glassBottomKey) private var glassBottom = NotchSettings.glassBottomDefault

    var body: some View {
        let size = model.bodySize
        let radii = model.radii

        VStack(spacing: 0) {
            // Franja negra fuera de la pantalla que se superpone con el borde de arriba de la forma,
            // para que nunca se vea una línea entre el notch y el borde (ver NotchGeometry.topOverflow).
            // La parte que se mete en la forma es una copia exacta de la forma, recortada a sus primeras
            // filas: así también cubre las orejas, con su misma curva y sin agregarles esquinas.
            VStack(spacing: 0) {
                Rectangle()
                    .fill(.black)
                    .frame(height: NotchGeometry.topOverflow)
                NotchShape(topCornerRadius: radii.top, bottomCornerRadius: radii.bottom)
                    .fill(.black)
                    .frame(height: size.height)
                    .frame(height: NotchGeometry.topSeam, alignment: .top)
                    .clipped()
            }
            .frame(width: size.width + 2 * radii.top)
            .padding(.bottom, -NotchGeometry.topSeam)
            .zIndex(1)
            .allowsHitTesting(false)

            ZStack(alignment: .top) {
                NotchBackground(
                    shape: NotchShape(topCornerRadius: radii.top, bottomCornerRadius: radii.bottom),
                    glass: glassBottom && model.state == .open
                )

                content
                    .padding(.horizontal, radii.top + 16)
                    .padding(.top, model.notchSize.height + 4)
                    .opacity(model.isContentVisible ? 1 : 0)
                    .blur(radius: model.isContentVisible ? 0 : NotchAnimation.contentBlur)
            }
            .frame(width: size.width + 2 * radii.top, height: size.height)
            .clipShape(NotchShape(topCornerRadius: radii.top, bottomCornerRadius: radii.bottom))
            .shadow(color: .black.opacity(model.state == .open ? 0.5 : 0), radius: 8, y: 2)
            .contentShape(NotchShape(topCornerRadius: radii.top, bottomCornerRadius: radii.bottom))
            .onHover { model.hoverChanged($0) }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    /// Contenido provisional, hasta que llegue la música (Fase 3).
    private var content: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 10)
                .fill(.orange.gradient)
                .frame(width: 50, height: 50)
            VStack(alignment: .leading, spacing: 2) {
                Text("Notchy").font(.headline)
                Text("Fase 1: ventana y animación").font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .foregroundStyle(.white)
    }
}
