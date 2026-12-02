import SwiftUI

/// Área del shelf en el notch abierto: AirDrop a la izquierda y lo guardado a la derecha.
/// Rellenos planos de blanco translúcido, como el resto de las áreas; al arrastrar encima, la zona
/// toma el color de acento.
struct ShelfView: View {
    let shelf: ShelfStore
    /// Hay algo arrastrándose sobre el notch.
    let isDropTargeted: Bool
    /// Dónde quedó la fila de archivos cuando tiene scroll: ahí deslizar mueve la fila y no cambia
    /// de pestaña.
    var onScrollFrame: (CGRect) -> Void = { _ in }

    /// Con más de esto, la fila no cabe y tiene scroll lateral.
    private static let visibleWithoutScroll = 3
    private static let panelRadius: CGFloat = 18
    /// Margen de la fila: también es lo que se desvanece en los bordes cuando hay scroll.
    private static let rowInset: CGFloat = 8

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
            RoundedRectangle(cornerRadius: Self.panelRadius, style: .continuous)
                .fill(isDropTargeted ? Color.accentColor.opacity(0.14) : .white.opacity(0.05))
            RoundedRectangle(cornerRadius: Self.panelRadius, style: .continuous)
                .strokeBorder(Color.accentColor.opacity(0.8), lineWidth: 1.5)
                .opacity(isDropTargeted ? 1 : 0)

            if shelf.isEmpty {
                emptyState
            } else {
                itemsRow
            }
        }
        .animation(.smooth(duration: 0.2), value: isDropTargeted)
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "tray.and.arrow.down.fill")
                .font(.system(size: 22))
                .symbolRenderingMode(.hierarchical)
                .symbolEffect(.bounce, value: isDropTargeted)
            Text(isDropTargeted ? "Release to add" : "Drop files here")
                .font(.system(size: 13, weight: .medium))
                .contentTransition(.opacity)
        }
        .foregroundStyle(isDropTargeted ? Color.accentColor : .white.opacity(0.5))
    }

    private var itemsRow: some View {
        let scrolls = shelf.items.count > Self.visibleWithoutScroll
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(shelf.items) { item in
                    ShelfItemTile(item: item, shelf: shelf)
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
            }
            .padding(.horizontal, Self.rowInset)
            .frame(maxHeight: .infinity)
        }
        // Si la fila se desplaza, los archivos se desvanecen en las orillas en vez de cortarse en seco.
        .mask {
            HStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                    .frame(width: scrolls ? Self.rowInset : 0)
                Rectangle()
                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: scrolls ? Self.rowInset : 0)
            }
        }
        .background {
            GeometryReader { proxy in
                let frame = scrolls ? proxy.frame(in: .global) : .null
                Color.clear
                    .onAppear { onScrollFrame(frame) }
                    .onChange(of: frame) { _, newFrame in onScrollFrame(newFrame) }
            }
        }
        .contextMenu {
            Button("AirDrop All") { shelf.airDrop(shelf.items) }
            Button("Clear Shelf", role: .destructive) { shelf.removeAll() }
        }
    }
}

// MARK: - Archivos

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
            Button("Open") { shelf.open(item) }
            if item.fileURL != nil {
                Button("Show in Finder") { shelf.revealInFinder(item) }
            }
            Button("Copy") { shelf.copy(item) }
            if item.shareableURL != nil {
                Button("Send with AirDrop") { shelf.airDrop([item]) }
            }
            Divider()
            Button("Remove from Shelf", role: .destructive) { shelf.remove(item) }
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

// MARK: - AirDrop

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
                    .symbolEffect(.variableColor.iterative.reversing, isActive: isTargeted)
                Text("AirDrop")
                    .font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(.white.opacity(isTargeted ? 1 : 0.75))
            .frame(width: 88)
            .frame(maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(isTargeted ? Color.accentColor.opacity(0.3) : .white.opacity(hovering ? 0.1 : 0.06)))
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .onDrop(of: [.fileURL, .url], isTargeted: $isTargeted) { providers in
            shelf.airDrop(providers)
            return true
        }
        .scaleEffect(isTargeted ? 1.04 : 1)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isTargeted)
        .animation(.smooth(duration: 0.15), value: hovering)
    }
}
