import SwiftUI

struct CleanupView: View {
    @EnvironmentObject private var cleanup: CleanupModel
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var browsers: BrowserCachesModel
    @State private var pending: CleanupCategory?
    @State private var pendingBrowser: BrowserCache?

    var body: some View {
        List {
            Section {
                HStack(spacing: 16) {
                    Image(systemName: "sparkles").font(.largeTitle).foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Spazio recuperabile").font(.headline)
                        Text(formatBytes(cleanup.totalReclaimable + browsers.sizeOutsideLibraryCaches))
                            .font(.title.bold().monospacedDigit())
                        Text("Gli elementi vengono spostati nel Cestino: svuotalo per liberare davvero lo spazio.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.vertical, 6)
            }

            Section("Categorie") {
                ForEach(cleanup.categories.filter { $0.group == .general }) { category in
                    CleanupRow(category: category) { pending = category }
                }
            }

            Section {
                if browsers.browsers.isEmpty {
                    Text(browsers.isLoading ? "Ricerca…" : "Nessuna cache di browser trovata").foregroundStyle(.secondary)
                }
                ForEach(browsers.browsers) { b in
                    BrowserRow(browser: b) { pendingBrowser = b }
                }
            } header: {
                HStack {
                    Text("Cache dei browser")
                    Spacer()
                    if browsers.isLoading { ProgressView().controlSize(.mini) }
                    Text(formatBytes(browsers.totalSize)).monospacedDigit()
                }
            } footer: {
                Text("Solo cache rigenerabili (pagine, script, shader, componenti scaricati). Cookie, accessi, cronologia, password, estensioni e dati dei siti non vengono toccati. Il browser deve essere chiuso.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                if developerCaches.isEmpty {
                    Text(isLoadingDeveloper ? "Ricerca…" : "Nessuna cache di sviluppo trovata").foregroundStyle(.secondary)
                }
                ForEach(developerCaches) { category in
                    CleanupRow(category: category) { pending = category }
                }
            } header: {
                HStack {
                    Text("Cache per sviluppatori")
                    Spacer()
                    Text(formatBytes(developerCaches.compactMap { cleanup.sizes[$0.id] ?? nil }.reduce(0, +)))
                        .monospacedDigit()
                }
            } footer: {
                Text("Pacchetti e build scaricati da uv, pip, npm, pnpm, Cargo, Go, Gradle, Maven, Homebrew e altri strumenti: vengono riscaricati quando servono. Sono elencate solo le cartelle presenti; anche le sottocartelle di ~/.cache. Alcune si trovano dentro «Cache delle app» e nel totale sono contate una volta sola.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Pulizia guidata")
        .toolbar {
            Button { cleanup.refreshAll(); browsers.refresh() } label: { Label("Aggiorna", systemImage: "arrow.clockwise") }
        }
        .onAppear {
            if cleanup.sizes.isEmpty { cleanup.refreshAll() }
            if browsers.lastUpdate == nil { browsers.refresh() }
        }
        .confirmationDialog(pendingBrowser.map { "Pulire la cache di \($0.name) (\(formatBytes($0.size)))?" } ?? "",
                            isPresented: Binding(get: { pendingBrowser != nil }, set: { if !$0 { pendingBrowser = nil } }),
                            titleVisibility: .visible) {
            if let b = pendingBrowser {
                Button("Sposta nel Cestino", role: .destructive) {
                    browsers.clean(b) {
                        cleanup.refreshAll()
                        model.syncWithDisk()
                        model.refreshVolume()
                    }
                    pendingBrowser = nil
                }
            }
            Button("Annulla", role: .cancel) { pendingBrowser = nil }
        } message: {
            Text("Verranno spostate nel Cestino \(pendingBrowser?.targets.count ?? 0) cartelle di cache. Restano cookie, accessi, cronologia ed estensioni; le pagine potrebbero caricarsi un po' più lentamente la prima volta.")
        }
        .alert("Browser", isPresented: Binding(
            get: { browsers.message != nil }, set: { if !$0 { browsers.message = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(browsers.message ?? "")
        }
        .confirmationDialog(dialogTitle, isPresented: Binding(
            get: { pending != nil }, set: { if !$0 { pending = nil } }
        ), titleVisibility: .visible) {
            if let c = pending {
                Button(c.action == .emptyTrash ? "Svuota Cestino" : c.command != nil ? "Pulisci" : "Sposta nel Cestino",
                       role: .destructive) {
                    cleanup.clean(c) { model.syncContents(of: c.url) }
                    pending = nil
                }
            }
            Button("Annulla", role: .cancel) { pending = nil }
        } message: {
            Text(dialogMessage)
        }
        .alert("Pulizia", isPresented: Binding(
            get: { cleanup.message != nil }, set: { if !$0 { cleanup.message = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(cleanup.message ?? "")
        }
    }

    /// Solo le cache presenti e non vuote (le righe già misurate restano visibili durante l'aggiornamento).
    private var developerCaches: [CleanupCategory] {
        cleanup.categories
            .filter { $0.group == .developer }
            .filter { c in
                guard let size = cleanup.sizes[c.id], let bytes = size else { return false }
                return bytes > 0
            }
            .sorted { (cleanup.sizes[$0.id] ?? nil) ?? 0 > (cleanup.sizes[$1.id] ?? nil) ?? 0 }
    }

    private var isLoadingDeveloper: Bool {
        cleanup.categories.contains { $0.group == .developer && cleanup.loading.contains($0.id) }
    }

    private var dialogMessage: String {
        guard let c = pending else { return "" }
        if c.action == .emptyTrash {
            return L("Gli elementi nel Cestino verranno eliminati definitivamente. L'operazione non è reversibile.")
        }
        if let command = c.command {
            return L("Se «\(command[0])» è installato verrà eseguito «\(command.joined(separator: " "))», che elimina definitivamente. Altrimenti il contenuto di «\(c.url.path)» verrà spostato nel Cestino.")
        }
        return L("Il contenuto di «\(c.url.path)» verrà spostato nel Cestino.")
    }

    private var dialogTitle: String {
        guard let c = pending else { return "" }
        let size = (cleanup.sizes[c.id] ?? nil).map(formatBytes) ?? "?"
        return c.action == .emptyTrash ? L("Svuotare il Cestino (\(size))?") : L("Pulire «\(c.title)» (\(size))?")
    }
}

private struct CleanupRow: View {
    @EnvironmentObject private var cleanup: CleanupModel
    let category: CleanupCategory
    let onClean: () -> Void

    private var size: Int64?? { cleanup.sizes[category.id] }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: category.icon)
                .font(.title2)
                .frame(width: 32)
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(category.title).font(.headline)
                Text(category.detail).font(.caption).foregroundStyle(.secondary)
                Text(category.url.path.replacingOccurrences(
                    of: FileManager.default.homeDirectoryForCurrentUser.path, with: "~"))
                    .font(.caption2.monospaced()).foregroundStyle(.tertiary)
            }
            Spacer()
            sizeLabel.frame(width: 90, alignment: .trailing)
            actionButton.frame(width: 110)
        }
        .padding(.vertical, 4)
        .contextMenu {
            Button("Mostra nel Finder") { NSWorkspace.shared.open(category.url) }
        }
    }

    @ViewBuilder private var sizeLabel: some View {
        if cleanup.loading.contains(category.id) || cleanup.busy.contains(category.id) {
            ProgressView().controlSize(.small)
        } else if let s = size, let bytes = s {
            Text(formatBytes(bytes)).monospacedDigit().fontWeight(.semibold)
        } else if size != nil {
            Text("Assente").foregroundStyle(.tertiary)
        } else {
            Text("—").foregroundStyle(.tertiary)
        }
    }

    @ViewBuilder private var actionButton: some View {
        let bytes = (size ?? nil) ?? 0
        switch category.action {
        case .review:
            Button("Apri") { NSWorkspace.shared.open(category.url) }
                .disabled(size == nil || (size ?? nil) == nil)
        case .emptyTrash:
            Button("Svuota", role: .destructive, action: onClean)
                .disabled(cleanup.busy.contains(category.id))
        case .trashContents:
            Button("Pulisci", action: onClean)
                .disabled(bytes == 0 || cleanup.busy.contains(category.id))
        }
    }
}

private struct BrowserRow: View {
    @EnvironmentObject private var browsers: BrowserCachesModel
    let browser: BrowserCache
    let onClean: () -> Void

    private var appIcon: NSImage? {
        for id in browser.bundleIDs {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                return NSWorkspace.shared.icon(forFile: url.path)
            }
        }
        return nil
    }

    var body: some View {
        let running = browsers.isRunning(browser)
        let busy = browsers.busy.contains(browser.id)
        HStack(spacing: 12) {
            Group {
                if let icon = appIcon {
                    Image(nsImage: icon).resizable()
                } else {
                    Image(systemName: "globe").font(.title2).foregroundStyle(.tint)
                }
            }
            .frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(browser.name).font(.headline)
                Text(summary).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                if running {
                    Label("In esecuzione: chiudilo per pulire la cache", systemImage: "exclamationmark.circle")
                        .font(.caption2).foregroundStyle(.orange)
                }
            }
            Spacer()
            Group {
                if busy { ProgressView().controlSize(.small) }
                else { Text(formatBytes(browser.size)).monospacedDigit().fontWeight(.semibold) }
            }
            .frame(width: 90, alignment: .trailing)
            Group {
                if running {
                    Button("Chiudi \(browser.name)") { browsers.quit(browser) }
                        .help("Chiede al browser di chiudersi normalmente: le schede vengono salvate.")
                } else {
                    Button("Pulisci", action: onClean).disabled(browser.size == 0 || busy)
                }
            }
            .frame(width: 110)
        }
        .padding(.vertical, 4)
        .contextMenu {
            ForEach(browser.targets, id: \.url) { t in
                Button("Mostra \(t.url.lastPathComponent) (\(formatBytes(t.size)))") {
                    NSWorkspace.shared.activateFileViewerSelecting([t.url])
                }
            }
        }
    }

    /// Le voci principali, es. "Cache 1,2 GB · Code Cache 297 MB · altre 6".
    private var summary: String {
        let top = browser.targets.sorted { $0.size > $1.size }
        let shown = top.prefix(3).filter { $0.size > 0 }.map { "\(label(for: $0.url)) \(formatBytes($0.size))" }
        let rest = top.count - shown.count
        return (shown + (rest > 0 ? [L("altre \(rest) cartelle")] : [])).joined(separator: " · ")
    }

    private func label(for url: URL) -> String {
        let name = url.lastPathComponent
        // Le cartelle profilo in ~/Library/Caches (Default, Profile 1) contengono la cache delle pagine.
        if name == "Default" || name.hasPrefix("Profile ") || name == "Guest Profile" { return "Cache (\(name))" }
        return name
    }
}
