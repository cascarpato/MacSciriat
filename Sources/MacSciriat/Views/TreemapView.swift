import SwiftUI

/// Treemap del contenuto della cartella: l'area di ogni riquadro è proporzionale alla dimensione.
struct TreemapView: View {
    let folder: FileNode
    @Binding var selection: Set<FileNode.ID>
    let onOpen: (FileNode) -> Void

    private let maxTiles = 60

    var body: some View {
        GeometryReader { geo in
            let tiles = makeTiles(in: CGRect(origin: .zero, size: geo.size))
            ZStack(alignment: .topLeading) {
                ForEach(tiles) { tile in
                    TileView(tile: tile, isSelected: tile.node.map { selection.contains($0.id) } ?? false)
                        .frame(width: max(0, tile.rect.width - 2), height: max(0, tile.rect.height - 2))
                        .offset(x: tile.rect.minX + 1, y: tile.rect.minY + 1)
                        .onTapGesture(count: 2) { if let n = tile.node { onOpen(n) } }
                        .onTapGesture {
                            guard let n = tile.node else { return }
                            if NSEvent.modifierFlags.contains(.command) {
                                if selection.contains(n.id) { selection.remove(n.id) } else { selection.insert(n.id) }
                            } else {
                                selection = [n.id]
                            }
                        }
                        .help(tile.node.map { "\($0.name) — \(formatBytes($0.size))" } ?? tile.label)
                }
            }
        }
        .overlay {
            if folder.size == 0 {
                Text("Cartella vuota").foregroundStyle(.secondary)
            }
        }
    }

    private func makeTiles(in rect: CGRect) -> [Tile] {
        let visible = folder.children.prefix(maxTiles).filter { $0.size > 0 }
        let rest = folder.children.dropFirst(maxTiles).reduce(Int64(0)) { $0 + $1.size }
        var values = visible.map { Double($0.size) }
        if rest > 0 { values.append(Double(rest)) }

        let rects = TreemapLayout.layout(values, in: rect)
        var tiles: [Tile] = []
        for (i, node) in visible.enumerated() {
            tiles.append(Tile(id: i, node: node, rect: rects[i], label: node.name,
                              sizeText: formatBytes(node.size), color: color(for: node, index: i)))
        }
        if rest > 0 {
            let others = folder.children.count - maxTiles
            tiles.append(Tile(id: -1, node: nil, rect: rects[visible.count], label: L("Altri \(others) elementi"),
                              sizeText: formatBytes(rest), color: .gray))
        }
        return tiles
    }

    private func color(for node: FileNode, index: Int) -> Color {
        if !node.isDirectory { return Color(hue: 0.08, saturation: 0.55, brightness: 0.85) }
        let hue = (0.55 + Double(index) * 0.083).truncatingRemainder(dividingBy: 1)
        return Color(hue: hue, saturation: 0.45, brightness: 0.8)
    }
}

private struct Tile: Identifiable {
    let id: Int
    let node: FileNode?
    let rect: CGRect
    let label: String
    let sizeText: String
    let color: Color
}

private struct TileView: View {
    let tile: Tile
    let isSelected: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: 4)
            .fill(tile.color.gradient)
            .overlay(alignment: .topLeading) {
                if tile.rect.width > 60 && tile.rect.height > 30 {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(tile.label).font(.caption.bold()).lineLimit(1)
                        Text(tile.sizeText).font(.caption2).opacity(0.85)
                    }
                    .foregroundStyle(.white)
                    .shadow(radius: 1)
                    .padding(5)
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(isSelected ? Color.white : Color.black.opacity(0.15), lineWidth: isSelected ? 3 : 1)
            }
            .contentShape(Rectangle())
    }
}

enum TreemapLayout {
    /// Layout "binario": divide ricorsivamente la lista (già ordinata per dimensione) in due metà
    /// di peso simile, tagliando sempre il lato più lungo. Semplice e con buone proporzioni.
    static func layout(_ values: [Double], in rect: CGRect) -> [CGRect] {
        var out = Array(repeating: CGRect.zero, count: values.count)

        func split(_ lo: Int, _ hi: Int, _ r: CGRect) {
            guard hi > lo else { return }
            if hi - lo == 1 { out[lo] = r; return }
            let total = values[lo..<hi].reduce(0, +)
            guard total > 0 else { return }

            var acc = 0.0
            var mid = lo
            while mid < hi - 1 && acc + values[mid] <= total / 2 {
                acc += values[mid]
                mid += 1
            }
            if mid == lo { acc = values[lo]; mid = lo + 1 }
            let f = acc / total

            if r.width >= r.height {
                let w = r.width * f
                split(lo, mid, CGRect(x: r.minX, y: r.minY, width: w, height: r.height))
                split(mid, hi, CGRect(x: r.minX + w, y: r.minY, width: r.width - w, height: r.height))
            } else {
                let h = r.height * f
                split(lo, mid, CGRect(x: r.minX, y: r.minY, width: r.width, height: h))
                split(mid, hi, CGRect(x: r.minX, y: r.minY + h, width: r.width, height: r.height - h))
            }
        }

        split(0, values.count, rect)
        return out
    }
}
