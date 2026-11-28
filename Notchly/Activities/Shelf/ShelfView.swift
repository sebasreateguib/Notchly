import SwiftUI

/// Área del shelf en el notch abierto: AirDrop a la izquierda y lo guardado a la derecha.
/// Mismo esquema que boring.notch (GPL-3.0): borde punteado que se ilumina al arrastrar encima.
struct ShelfView: View {
    let shelf: ShelfStore
    /// Hay algo arrastrándose sobre el notch.
    let isDropTargeted: Bool
    /// Dónde quedó la fila de archivos cuando tiene scroll: ahí deslizar mueve la fila y no cambia
    /// de pestaña.
    var onScrollFrame: (CGRect) -> Void = { _ in }

    /// Con más de esto, la fila no cabe y tiene scroll lateral.
    private static let visibleWithoutScroll = 3

    var body: some View {
        HStack(spacing: 10) {
            AirDropTile(shelf: shelf)
            itemsArea
        }
        .frame(maxWidth: .infinity, maxHeight: MusicPlayerView.artworkSize, alignment: .top)
        .onAppear { shelf.removeMissingFiles() }
    }

    private var itemsArea: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(isDropTargeted ? Color.accentColor.opacity(0.9) : .white.opacity(0.12),
                              style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [8, 6]))
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(isDropTargeted ? Color.accentColor.opacity(0.08) : .clear))

            if shelf.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "tray.and.arrow.down.fill")
                        .font(.system(size: 22))
                        .symbolRenderingMode(.hierarchical)
                    Text("Suelta archivos aquí")
                        .font(.system(size: 13, weight: .medium))
                }
                .foregroundStyle(.white.opacity(0.5))
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(shelf.items) { item in
                            ShelfItemTile(item: item, shelf: shelf)
                                .transition(.scale(scale: 0.6).combined(with: .opacity))
                        }
                    }
                    .padding(.horizontal, 8)
                    .frame(maxHeight: .infinity)
                }
                .background {
                    GeometryReader { proxy in
                        let frame = shelf.items.count > Self.visibleWithoutScroll ? proxy.frame(in: .global) : .null
                        Color.clear
                            .onAppear { onScrollFrame(frame) }
                            .onChange(of: frame) { _, newFrame in onScrollFrame(newFrame) }
                    }
                }
                .contextMenu {
                    Button("Enviar todo por AirDrop") { shelf.airDrop(shelf.items) }
                    Button("Vaciar shelf", role: .destructive) { shelf.removeAll() }
                }
            }
        }
        .animation(.smooth(duration: 0.2), value: isDropTargeted)
    }
}

/// Un archivo, link o texto del shelf. Se arrastra para sacarlo, doble clic para abrirlo.
private struct ShelfItemTile: View {
    let item: ShelfItem
    let shelf: ShelfStore

    @State private var hovering = false

    var body: some View {
        VStack(spacing: 5) {
            icon
                .frame(width: 48, height: 48)
            Text(item.title)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.85))
                .lineLimit(2)
                .truncationMode(.middle)
                .multilineTextAlignment(.center)
                .frame(width: 70, height: 26, alignment: .top)
        }
        .padding(.vertical, 6)
        .frame(width: 78)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(.white.opacity(hovering ? 0.08 : 0)))
        .overlay(alignment: .topTrailing) {
            if hovering {
                Button { shelf.remove(item) } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.black, .white.opacity(0.85))
                }
                .buttonStyle(.plain)
                .offset(x: -2, y: 2)
                .transition(.scale.combined(with: .opacity))
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .animation(.smooth(duration: 0.15), value: hovering)
        .onTapGesture(count: 2) { shelf.open(item) }
        .onDrag {
            shelf.isDraggingOut = true
            return item.itemProvider
        }
        .contextMenu {
            Button("Abrir") { shelf.open(item) }
            if item.fileURL != nil {
                Button("Mostrar en Finder") { shelf.revealInFinder(item) }
            }
            Button("Copiar") { shelf.copy(item) }
            if item.shareableURL != nil {
                Button("Enviar por AirDrop") { shelf.airDrop([item]) }
            }
            Divider()
            Button("Quitar del shelf", role: .destructive) { shelf.remove(item) }
        }
        .onAppear { shelf.loadThumbnail(for: item) }
    }

    @ViewBuilder
    private var icon: some View {
        switch item.kind {
        case .file:
            if let thumbnail = shelf.thumbnails[item.id] {
                Image(nsImage: thumbnail).resizable().aspectRatio(contentMode: .fit)
            } else if let url = item.fileURL {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                symbolIcon("questionmark.folder")
            }
        case .link:
            symbolIcon("link")
        case .text:
            symbolIcon("text.quote")
        }
    }

    private func symbolIcon(_ name: String) -> some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(.white.opacity(0.1))
            .overlay(Image(systemName: name).font(.system(size: 20)).foregroundStyle(.white.opacity(0.75)))
    }
}

/// Soltar un archivo aquí lo manda por AirDrop sin guardarlo. Clic: manda todo el shelf.
private struct AirDropTile: View {
    let shelf: ShelfStore

    @State private var isTargeted = false
    @State private var hovering = false

    var body: some View {
        Button { shelf.airDrop(shelf.items) } label: {
            VStack(spacing: 8) {
                Image(systemName: "dot.radiowaves.left.and.right")
                    .font(.system(size: 22, weight: .medium))
                Text("AirDrop")
                    .font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(.white.opacity(isTargeted ? 1 : 0.75))
            .frame(width: 88)
            .frame(maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(isTargeted ? Color.accentColor.opacity(0.3) : .white.opacity(hovering ? 0.1 : 0.06)))
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .onDrop(of: [.fileURL, .url], isTargeted: $isTargeted) { providers in
            shelf.airDrop(providers)
            return true
        }
        .scaleEffect(isTargeted ? 1.04 : 1)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isTargeted)
    }
}
