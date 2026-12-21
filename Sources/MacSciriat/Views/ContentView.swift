import SwiftUI

enum SidebarItem: String, Hashable {
    case browser, largeFiles, cleanup, docker, homebrew, llm, simulators, timeMachine

    /// Sezione iniziale da riga di comando, es. `open MacSciriat.app --args -section docker`.
    static var launchSelection: SidebarItem {
        UserDefaults.standard.string(forKey: "section").flatMap(SidebarItem.init(rawValue:)) ?? .browser
    }
}

struct ContentView: View {
    @EnvironmentObject private var model: AppModel
    @State private var selection: SidebarItem? = SidebarItem.launchSelection

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section {
                    VolumeCard(volume: model.volume)
                }
                Section("Analisi") {
                    Label("Esplora", systemImage: "square.grid.3x3.square").tag(SidebarItem.browser)
                    Label("File più grandi", systemImage: "doc.badge.ellipsis").tag(SidebarItem.largeFiles)
                }
                Section("Libera spazio") {
                    Label("Pulizia guidata", systemImage: "sparkles").tag(SidebarItem.cleanup)
                    Label("Docker", systemImage: "shippingbox").tag(SidebarItem.docker)
                    Label("Homebrew", systemImage: "mug").tag(SidebarItem.homebrew)
                    Label("Modelli LLM", systemImage: "brain").tag(SidebarItem.llm)
                    Label("Simulatori Xcode", systemImage: "ipad.and.iphone").tag(SidebarItem.simulators)
                    Label("Time Machine", systemImage: "clock.arrow.circlepath").tag(SidebarItem.timeMachine)
                }
            }
            .navigationSplitViewColumnWidth(min: 220, ideal: 250)
        } detail: {
            switch selection ?? .browser {
            case .browser: BrowserView()
            case .largeFiles: LargeFilesView()
            case .cleanup: CleanupView()
            case .docker: DockerView()
            case .homebrew: HomebrewView()
            case .llm: LLMView()
            case .simulators: SimulatorsView()
            case .timeMachine: TimeMachineView()
            }
        }
        .onAppear {
            // Scansione automatica da riga di comando: `--args -scanPath ~/Progetti`.
            if model.root == nil, !model.isScanning,
               let path = UserDefaults.standard.string(forKey: "scanPath") {
                model.scan(URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true))
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.syncWithDisk()
        }
        .alert("Attenzione", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}

struct VolumeCard: View {
    let volume: VolumeInfo?

    var body: some View {
        if let v = volume {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: "internaldrive")
                    Text(v.name).font(.headline)
                }
                ProgressView(value: Double(v.used), total: Double(max(v.total, 1)))
                    .tint(usageColor(v))
                HStack {
                    Text("\(formatBytes(v.used)) usati")
                    Spacer()
                    Text("\(formatBytes(v.available)) liberi").foregroundStyle(.secondary)
                }
                .font(.caption)
                .monospacedDigit()
            }
            .padding(.vertical, 4)
        } else {
            Text("Informazioni sul disco non disponibili").font(.caption)
        }
    }

    private func usageColor(_ v: VolumeInfo) -> Color {
        let ratio = Double(v.used) / Double(max(v.total, 1))
        return ratio > 0.9 ? .red : ratio > 0.75 ? .orange : .accentColor
    }
}

/// Dialogo di conferma riutilizzabile per lo spostamento nel Cestino.
struct TrashConfirmation: ViewModifier {
    @Binding var pending: [FileNode]
    let onConfirm: ([FileNode]) -> Void

    func body(content: Content) -> some View {
        content.confirmationDialog(
            title,
            isPresented: Binding(get: { !pending.isEmpty }, set: { if !$0 { pending = [] } }),
            titleVisibility: .visible
        ) {
            Button("Sposta nel Cestino", role: .destructive) {
                let nodes = pending
                pending = []
                onConfirm(nodes)
            }
            Button("Annulla", role: .cancel) { pending = [] }
        } message: {
            Text("Potrai recuperarli dal Cestino. Lo spazio verrà liberato quando svuoterai il Cestino.")
        }
    }

    private var title: String {
        let total = formatBytes(pending.reduce(0) { $0 + $1.size })
        if pending.count == 1, let n = pending.first {
            return L("Spostare «\(n.name)» (\(total)) nel Cestino?")
        }
        return L("Spostare \(pending.count) elementi (\(total)) nel Cestino?")
    }
}

extension View {
    func trashConfirmation(_ pending: Binding<[FileNode]>, onConfirm: @escaping ([FileNode]) -> Void) -> some View {
        modifier(TrashConfirmation(pending: pending, onConfirm: onConfirm))
    }
}

enum FileIcon {
    static func image(for node: FileNode) -> NSImage {
        let img = NSWorkspace.shared.icon(forFile: node.url.path)
        img.size = NSSize(width: 16, height: 16)
        return img
    }
}
