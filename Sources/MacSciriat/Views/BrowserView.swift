import SwiftUI

struct BrowserView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Group {
            if model.isScanning {
                ScanningView()
            } else if let current = model.current {
                FolderView(folder: current)
            } else {
                WelcomeView()
            }
        }
        .navigationTitle(model.current?.name ?? "MacSciriat")
    }
}

// MARK: - Benvenuto

struct WelcomeView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "chart.pie.fill")
                .font(.system(size: 64))
                .foregroundStyle(.tint)
            VStack(spacing: 6) {
                Text("Scopri cosa occupa spazio sul tuo Mac").font(.title2.bold())
                Text("Analizza una cartella, individua i file più ingombranti e libera spazio in sicurezza.")
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 12) {
                Button {
                    model.scan(FileManager.default.homeDirectoryForCurrentUser)
                } label: {
                    Label("Analizza Home", systemImage: "house")
                }
                .buttonStyle(.borderedProminent)

                Button {
                    model.scan(URL(fileURLWithPath: "/"))
                } label: {
                    Label("Analizza intero disco", systemImage: "internaldrive")
                }

                Button {
                    model.chooseFolderAndScan()
                } label: {
                    Label("Scegli cartella…", systemImage: "folder")
                }
            }
            .controlSize(.large)

            GroupBox {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "lock.shield").foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Per risultati completi concedi l'Accesso completo al disco.")
                            .font(.callout.bold())
                        Text("Senza questo permesso macOS nasconde alcune cartelle (Mail, Messaggi, Cestino…) e le loro dimensioni non verranno conteggiate.")
                            .font(.callout).foregroundStyle(.secondary)
                        Button("Apri Impostazioni privacy") {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                        .buttonStyle(.link)
                    }
                }
                .frame(maxWidth: 520, alignment: .leading)
                .padding(4)
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Scansione in corso

struct ScanningView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let s = model.progressSnapshot
        VStack(spacing: 16) {
            ProgressView().controlSize(.large)
            Text("Analisi in corso…").font(.title3.bold())
            HStack(spacing: 24) {
                VStack {
                    Text(s.files.formatted()).font(.title2.monospacedDigit())
                    Text("file").font(.caption).foregroundStyle(.secondary)
                }
                VStack {
                    Text(formatBytes(s.bytes)).font(.title2.monospacedDigit())
                    Text("analizzati").font(.caption).foregroundStyle(.secondary)
                }
            }
            Text(s.currentPath)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: 600)
            Button("Annulla", role: .cancel) { model.cancelScan() }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Cartella

struct FolderView: View {
    @EnvironmentObject private var model: AppModel
    let folder: FileNode
    @State private var selection = Set<FileNode.ID>()
    @State private var pendingTrash: [FileNode] = []

    private var selectedNodes: [FileNode] {
        folder.children.filter { selection.contains($0.id) }
    }

    var body: some View {
        let _ = model.revision
        VStack(spacing: 0) {
            BreadcrumbBar(folder: folder)
            Divider()
            VSplitView {
                TreemapView(folder: folder, selection: $selection) { model.open($0) }
                    .frame(minHeight: 160, idealHeight: 260)
                    .padding(8)
                FolderTable(folder: folder, selection: $selection, pendingTrash: $pendingTrash)
                    .frame(minHeight: 200)
            }
            Divider()
            footer
        }
        .onChange(of: folder) {
            selection = []
            model.syncWithDisk()
        }
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button { model.goUp() } label: { Label("Su", systemImage: "chevron.up") }
                    .disabled(folder.parent == nil)
                    .keyboardShortcut(.upArrow, modifiers: .command)
            }
            ToolbarItemGroup {
                Button { model.reveal(selectedNodes.isEmpty ? [folder] : selectedNodes) } label: {
                    Label("Mostra nel Finder", systemImage: "magnifyingglass")
                }
                Button { pendingTrash = selectedNodes } label: {
                    Label("Sposta nel Cestino", systemImage: "trash")
                }
                .disabled(selection.isEmpty)
                .keyboardShortcut(.delete, modifiers: .command)
                Button { model.rescan() } label: { Label("Ripeti scansione", systemImage: "arrow.clockwise") }
                Button { model.chooseFolderAndScan() } label: { Label("Analizza cartella…", systemImage: "folder.badge.plus") }
            }
        }
        .trashConfirmation($pendingTrash) { nodes in
            model.moveToTrash(nodes)
            selection = []
        }
    }

    private var footer: some View {
        HStack {
            if model.isWatching {
                Label("In tempo reale", systemImage: "dot.radiowaves.left.and.right")
                    .foregroundStyle(.green)
                    .help("Le modifiche ai file vengono rilevate automaticamente (FSEvents)")
            }
            Text("\(folder.itemCount.formatted()) elementi · \(formatBytes(folder.size))")
            if !selection.isEmpty {
                Text("· selezionati \(selection.count) (\(formatBytes(selectedNodes.reduce(0) { $0 + $1.size })))")
                    .foregroundStyle(.tint)
            }
            Spacer()
        }
        .font(.caption)
        .monospacedDigit()
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }
}

struct BreadcrumbBar: View {
    @EnvironmentObject private var model: AppModel
    let folder: FileNode

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                ForEach(Array(folder.pathFromRoot.enumerated()), id: \.element.id) { index, node in
                    if index > 0 {
                        Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                    }
                    Button {
                        model.current = node
                    } label: {
                        HStack(spacing: 4) {
                            Image(nsImage: FileIcon.image(for: node))
                            Text(node.name)
                            Text(formatBytes(node.size)).foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.borderless)
                    .fontWeight(node === folder ? .semibold : .regular)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }
}

struct FolderTable: View {
    @EnvironmentObject private var model: AppModel
    let folder: FileNode
    @Binding var selection: Set<FileNode.ID>
    @Binding var pendingTrash: [FileNode]

    var body: some View {
        let total = max(folder.size, 1)
        Table(folder.children, selection: $selection) {
            TableColumn("Nome") { node in
                HStack(spacing: 6) {
                    Image(nsImage: FileIcon.image(for: node))
                    Text(node.name).lineLimit(1).truncationMode(.middle)
                    if node.isUnreadable {
                        Image(systemName: "lock.fill").foregroundStyle(.orange)
                            .help("Contenuto non leggibile: serve l'Accesso completo al disco")
                    }
                }
            }
            .width(min: 200, ideal: 340)

            TableColumn("Dimensione") { node in
                SizeBar(fraction: Double(node.size) / Double(total), text: formatBytes(node.size),
                        isDirectory: node.isDirectory)
            }
            .width(min: 140, ideal: 220)

            TableColumn("%") { node in
                Text((Double(node.size) / Double(total)).formatted(.percent.precision(.fractionLength(1))))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .width(60)

            TableColumn("Elementi") { node in
                Text(node.isDirectory ? node.itemCount.formatted() : "—")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .width(80)
        }
        .contextMenu(forSelectionType: FileNode.ID.self) { ids in
            let nodes = folder.children.filter { ids.contains($0.id) }
            if !nodes.isEmpty {
                if nodes.count == 1, let n = nodes.first {
                    Button(n.isDirectory ? "Apri cartella" : "Apri") { model.open(n) }
                }
                Button("Mostra nel Finder") { model.reveal(nodes) }
                Divider()
                Button("Sposta nel Cestino", role: .destructive) { pendingTrash = nodes }
            }
        } primaryAction: { ids in
            if let n = folder.children.first(where: { ids.contains($0.id) }) { model.open(n) }
        }
    }
}

struct SizeBar: View {
    let fraction: Double
    let text: String
    let isDirectory: Bool

    var body: some View {
        HStack(spacing: 8) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.quaternary)
                    Capsule()
                        .fill(isDirectory ? Color.accentColor : Color.orange)
                        .frame(width: max(2, geo.size.width * min(max(fraction, 0), 1)))
                }
            }
            .frame(height: 6)
            Text(text)
                .monospacedDigit()
                .frame(width: 72, alignment: .trailing)
        }
    }
}
