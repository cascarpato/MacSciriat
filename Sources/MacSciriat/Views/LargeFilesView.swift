import SwiftUI

struct LargeFilesView: View {
    @EnvironmentObject private var model: AppModel
    @State private var selection = Set<FileNode.ID>()
    @State private var pendingTrash: [FileNode] = []

    private var selectedNodes: [FileNode] {
        model.largeFiles.filter { selection.contains($0.id) }
    }

    var body: some View {
        let _ = model.revision
        Group {
            if model.root == nil {
                ContentUnavailableView("Nessuna scansione",
                                       systemImage: "doc.badge.ellipsis",
                                       description: Text("Avvia un'analisi da «Esplora» per vedere i file più grandi."))
            } else if model.largeFiles.isEmpty {
                ContentUnavailableView("Nessun file oltre 50 MB", systemImage: "checkmark.circle")
            } else {
                VStack(spacing: 0) {
                    table
                    Divider()
                    HStack {
                        Text("\(model.largeFiles.count) file ≥ 50 MB · totale \(formatBytes(model.largeFiles.reduce(0) { $0 + $1.size }))")
                        if !selection.isEmpty {
                            Text("· selezionati \(formatBytes(selectedNodes.reduce(0) { $0 + $1.size }))").foregroundStyle(.tint)
                        }
                        Spacer()
                    }
                    .font(.caption)
                    .monospacedDigit()
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                }
            }
        }
        .navigationTitle("File più grandi")
        .onAppear { model.syncWithDisk() }
        .toolbar {
            ToolbarItemGroup {
                Button { model.reveal(selectedNodes) } label: { Label("Mostra nel Finder", systemImage: "magnifyingglass") }
                    .disabled(selection.isEmpty)
                Button { pendingTrash = selectedNodes } label: { Label("Sposta nel Cestino", systemImage: "trash") }
                    .disabled(selection.isEmpty)
                    .keyboardShortcut(.delete, modifiers: .command)
            }
        }
        .trashConfirmation($pendingTrash) { nodes in
            model.moveToTrash(nodes)
            selection = []
        }
    }

    private var table: some View {
        let maxSize = max(model.largeFiles.first?.size ?? 1, 1)
        let rootPath = model.root?.url.path ?? ""
        return Table(model.largeFiles, selection: $selection) {
            TableColumn("Nome") { node in
                HStack(spacing: 6) {
                    Image(nsImage: FileIcon.image(for: node))
                    Text(node.name).lineLimit(1).truncationMode(.middle)
                }
            }
            .width(min: 180, ideal: 260)

            TableColumn("Percorso") { node in
                Text(relativePath(node.url.deletingLastPathComponent().path, root: rootPath))
                    .lineLimit(1)
                    .truncationMode(.head)
                    .foregroundStyle(.secondary)
            }
            .width(min: 160, ideal: 320)

            TableColumn("Dimensione") { node in
                SizeBar(fraction: Double(node.size) / Double(maxSize), text: formatBytes(node.size), isDirectory: false)
            }
            .width(min: 140, ideal: 200)
        }
        .contextMenu(forSelectionType: FileNode.ID.self) { ids in
            let nodes = model.largeFiles.filter { ids.contains($0.id) }
            if !nodes.isEmpty {
                if nodes.count == 1, let n = nodes.first {
                    Button("Apri") { model.open(n) }
                }
                Button("Mostra nel Finder") { model.reveal(nodes) }
                Divider()
                Button("Sposta nel Cestino", role: .destructive) { pendingTrash = nodes }
            }
        } primaryAction: { ids in
            model.reveal(model.largeFiles.filter { ids.contains($0.id) })
        }
    }

    private func relativePath(_ path: String, root: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if path.hasPrefix(home) { return "~" + path.dropFirst(home.count) }
        return path
    }
}
