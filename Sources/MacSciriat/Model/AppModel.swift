import AppKit
import CoreServices
import Foundation

@MainActor
final class AppModel: ObservableObject {
    @Published var root: FileNode?
    @Published var current: FileNode?
    @Published var largeFiles: [FileNode] = []
    @Published var isScanning = false
    @Published var progressSnapshot = ScanProgress.Snapshot(files: 0, bytes: 0, currentPath: "")
    @Published var volume: VolumeInfo?
    @Published var errorMessage: String?
    /// Incrementato quando l'albero cambia (i nodi non sono osservabili).
    @Published var revision = 0
    /// Aggiornamento in tempo reale (FSEvents) attivo sull'albero corrente.
    @Published var isWatching = false

    nonisolated static let largeFileThreshold: Int64 = 50 * 1024 * 1024
    nonisolated static let largeFileLimit = 300

    // Stato degli aggiornamenti in tempo reale (vedi AppModel+LiveUpdates.swift).
    var watcher: FileSystemWatcher?
    var pendingChanges: [String: Bool] = [:]
    var isApplyingChanges = false
    /// Percorso reale (senza link simbolici) della radice: è quello che riporta FSEvents.
    var watchedRealPath: String?
    /// Collegamenti fisici già contati nell'albero corrente (condiviso con gli aggiornamenti in tempo reale).
    var hardLinks = HardLinkRegistry()

    private var progress: ScanProgress?
    private var timer: Timer?
    private(set) var lastScannedURL: URL?

    init() {
        refreshVolume()
    }

    func refreshVolume() {
        volume = VolumeInfo.forURL(URL(fileURLWithPath: "/"))
    }

    // MARK: - Scansione

    func scan(_ url: URL) {
        cancelScan()
        let p = ScanProgress()
        let links = HardLinkRegistry()
        hardLinks = links
        progress = p
        lastScannedURL = url
        isScanning = true
        root = nil
        current = nil
        largeFiles = []
        progressSnapshot = p.snapshot()
        // Le modifiche fatte durante la scansione verranno recuperate da FSEvents.
        let watchSince = FileSystemWatcher.currentEventID

        timer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.pollProgress() }
        }

        Task.detached(priority: .userInitiated) { [weak self] in
            let node = DiskScanner.scan(url: url, progress: p, links: links)
            let large = DiskScanner.largestFiles(in: node, minSize: AppModel.largeFileThreshold,
                                                 limit: AppModel.largeFileLimit)
            await self?.finishScan(root: node, largeFiles: large, progress: p, watchSince: watchSince)
        }
    }

    private func finishScan(root node: FileNode, largeFiles large: [FileNode], progress p: ScanProgress,
                            watchSince: FSEventStreamEventId) {
        guard progress === p, !p.isCancelled else { return }
        timer?.invalidate()
        timer = nil
        root = node
        current = node
        largeFiles = large
        isScanning = false
        revision += 1
        refreshVolume()
        startWatching(node, since: watchSince)
    }

    func rescan() {
        if let url = lastScannedURL { scan(url) }
    }

    func cancelScan() {
        stopWatching()
        progress?.cancel()
        progress = nil
        timer?.invalidate()
        timer = nil
        isScanning = false
    }

    private func pollProgress() {
        guard let p = progress else { return }
        progressSnapshot = p.snapshot()
    }

    func chooseFolderAndScan() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = L("Analizza")
        panel.message = L("Scegli la cartella o il disco da analizzare")
        if panel.runModal() == .OK, let url = panel.url {
            scan(url)
        }
    }

    // MARK: - Navigazione

    func open(_ node: FileNode) {
        if node.isDirectory {
            current = node
        } else {
            NSWorkspace.shared.open(node.url)
        }
    }

    func goUp() {
        if let parent = current?.parent { current = parent }
    }

    func reveal(_ nodes: [FileNode]) {
        NSWorkspace.shared.activateFileViewerSelecting(nodes.map(\.url))
    }

    // MARK: - Eliminazione

    /// Toglie un nodo dall'albero e dalla lista dei file grandi, aggiornando le dimensioni.
    func detach(_ node: FileNode) {
        node.parent?.remove(child: node)
        largeFiles.removeAll { $0 === node || node.isAncestor(of: $0) }
        if let cur = current, cur === node || node.isAncestor(of: cur) {
            current = node.parent ?? root
        }
    }

    /// Esiste ancora sul disco? Usa lstat, così i link simbolici rotti non vengono scambiati per file cancellati.
    nonisolated static func exists(_ url: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: url.path)) != nil
    }

    /// Rimuove dall'albero gli elementi cancellati fuori da questa vista
    /// (Finder, Pulizia guidata, altre app): controlla la lista dei file grandi
    /// e il contenuto della cartella aperta.
    func syncWithDisk() {
        guard root != nil, !isScanning else { return }
        var candidates = largeFiles
        if let current { candidates += current.children }
        let missing = candidates.filter { !Self.exists($0.url) }
        guard !missing.isEmpty else { return }
        for node in missing where node.parent != nil { detach(node) }
        revision += 1
        refreshVolume()
    }

    /// Da chiamare dopo aver svuotato una cartella (es. Pulizia guidata).
    func syncContents(of url: URL) {
        guard !isScanning, let node = findNode(url) else { syncWithDisk(); return }
        for child in node.children where !Self.exists(child.url) {
            detach(child)
        }
        revision += 1
        syncWithDisk()
        refreshVolume()
    }

    /// Trova il nodo corrispondente a un percorso, se fa parte della scansione.
    func findNode(_ url: URL) -> FileNode? {
        guard let root else { return nil }
        let rootPath = root.url.standardizedFileURL.path
        let target = url.standardizedFileURL.path
        if target == rootPath { return root }
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        guard target.hasPrefix(prefix) else { return nil }
        var node = root
        for component in target.dropFirst(prefix.count).split(separator: "/") {
            guard let next = node.children.first(where: { $0.name == component }) else { return nil }
            node = next
        }
        return node
    }

    /// Sposta gli elementi nel Cestino e aggiorna l'albero.
    func moveToTrash(_ nodes: [FileNode]) {
        var failures: [String] = []
        for node in nodes {
            do {
                try FileManager.default.trashItem(at: node.url, resultingItemURL: nil)
                detach(node)
            } catch {
                failures.append("• \(node.name): \(error.localizedDescription)")
            }
        }
        if !failures.isEmpty {
            errorMessage = L("Alcuni elementi non sono stati spostati nel Cestino:\n") + failures.joined(separator: "\n")
        }
        revision += 1
        refreshVolume()
    }
}
