import CoreServices
import Foundation

/// Aggiornamento in tempo reale dell'albero tramite FSEvents.
///
/// FSEvents segnala le cartelle il cui contenuto è cambiato. Per ognuna si rilegge
/// solo il contenuto diretto: file spariti → rimossi, file nuovi o cambiati → aggiornati,
/// cartelle nuove → scansionate. Le dimensioni vengono propagate a tutti gli antenati.
extension AppModel {
    func startWatching(_ root: FileNode, since: FSEventStreamEventId) {
        stopWatching()
        let watcher = FileSystemWatcher { [weak self] events in
            Task { @MainActor in self?.enqueue(events) }
        }
        watchedRealPath = Self.realPath(root.url.path)
        isWatching = watcher.start(path: root.url.path, since: since)
        self.watcher = isWatching ? watcher : nil
    }

    func stopWatching() {
        watcher?.stop()
        watcher = nil
        watchedRealPath = nil
        isWatching = false
        pendingChanges = [:]
    }

    private func enqueue(_ events: [FileSystemWatcher.Event]) {
        guard isWatching else { return }
        for event in events {
            let path = Self.normalize(event.path)
            pendingChanges[path] = (pendingChanges[path] ?? false) || event.mustScanSubdirectories
        }
        processNextChange()
    }

    /// Elabora le modifiche una alla volta, così l'albero viene toccato solo dal main thread
    /// e mai da due aggiornamenti in contemporanea.
    private func processNextChange() {
        guard !isApplyingChanges, isWatching, root != nil,
              let (path, deep) = pendingChanges.popFirst() else { return }

        guard let target = deepestNode(forPath: path) else {
            processNextChange()
            return
        }

        isApplyingChanges = true
        let url = target.url
        let links = hardLinks

        if deep && target !== root {
            // Eventi persi dal sistema: si riscansiona l'intero sottoalbero.
            Task.detached(priority: .utility) { [weak self] in
                let fresh = DiskScanner.exists(url) ? DiskScanner.scan(url: url, progress: ScanProgress(), links: links) : nil
                await self?.replace(target, with: fresh)
            }
        } else {
            let knownDirectories = Set(target.children.filter(\.isDirectory).map(\.name))
            Task.detached(priority: .utility) { [weak self] in
                let entries = DiskScanner.refreshListing(of: url, knownDirectories: knownDirectories, links: links)
                await self?.apply(entries, to: target)
            }
        }
    }

    private func finishChange() {
        isApplyingChanges = false
        revision += 1
        if pendingChanges.isEmpty {
            refreshVolume()
        } else {
            processNextChange()
        }
    }

    // MARK: - Applicazione delle modifiche

    private func apply(_ entries: [DiskScanner.ListingEntry]?, to node: FileNode) {
        defer { finishChange() }
        guard isAttached(node) else { return }

        guard let entries else {
            // Cartella non più leggibile: se è stata cancellata la togliamo.
            if node !== root && !Self.exists(node.url) { detach(node) }
            return
        }

        let existing = Dictionary(node.children.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        let names = Set(entries.map(\.name))

        for child in node.children where !names.contains(child.name) {
            detach(child)
        }

        for entry in entries {
            if let old = existing[entry.name] {
                if old.isDirectory != entry.isDirectory {
                    detach(old)
                    addNew(entry, to: node)
                } else if !old.isDirectory && old.size != entry.size {
                    let delta = entry.size - old.size
                    old.size = entry.size
                    old.parent?.adjust(size: delta, items: 0)
                    updateLargeFiles(with: old)
                }
            } else {
                addNew(entry, to: node)
            }
        }

        node.resortUpwards()
        sortLargeFiles()
    }

    private func addNew(_ entry: DiskScanner.ListingEntry, to parent: FileNode) {
        if entry.isDirectory {
            guard let subtree = entry.subtree else { return }
            parent.add(child: subtree)
            largeFiles += DiskScanner.largestFiles(in: subtree, minSize: Self.largeFileThreshold,
                                                   limit: Self.largeFileLimit)
        } else {
            let file = FileNode(url: parent.url.appendingPathComponent(entry.name), name: entry.name,
                                isDirectory: false, size: entry.size, itemCount: 1)
            parent.add(child: file)
            updateLargeFiles(with: file)
        }
    }

    /// Sostituisce un sottoalbero con una nuova scansione (nil = cartella eliminata).
    private func replace(_ old: FileNode, with fresh: FileNode?) {
        defer { finishChange() }
        guard isAttached(old), let parent = old.parent else { return }

        let currentURL = current.flatMap { cur in (cur === old || old.isAncestor(of: cur)) ? cur.url : nil }
        detach(old)
        if let fresh {
            parent.add(child: fresh)
            largeFiles += DiskScanner.largestFiles(in: fresh, minSize: Self.largeFileThreshold,
                                                   limit: Self.largeFileLimit)
            parent.resortUpwards()
            sortLargeFiles()
        }
        if let currentURL {
            current = findNode(currentURL) ?? parent
        }
    }

    // MARK: - Lista file grandi

    private func updateLargeFiles(with file: FileNode) {
        let isListed = largeFiles.contains { $0 === file }
        if file.size >= Self.largeFileThreshold {
            if !isListed { largeFiles.append(file) }
        } else if isListed {
            largeFiles.removeAll { $0 === file }
        }
    }

    private func sortLargeFiles() {
        largeFiles.sort { $0.size > $1.size }
        if largeFiles.count > Self.largeFileLimit {
            largeFiles = Array(largeFiles.prefix(Self.largeFileLimit))
        }
    }

    // MARK: - Helpers

    /// Il nodo fa ancora parte dell'albero corrente?
    private func isAttached(_ node: FileNode) -> Bool {
        guard let root else { return false }
        return node === root || root.isAncestor(of: node)
    }

    /// Il nodo più profondo dell'albero che contiene il percorso indicato
    /// (una cartella nuova verrà scoperta rileggendo il suo antenato noto).
    private func deepestNode(forPath path: String) -> FileNode? {
        guard let root else { return nil }
        // FSEvents riporta il percorso reale (es. /private/var/… per /var/…):
        // si confronta sia con il percorso dell'albero sia con quello reale.
        let candidates = [Self.normalize(root.url.standardizedFileURL.path), watchedRealPath].compactMap { $0 }
        var relative: Substring?
        for rootPath in candidates {
            if path == rootPath { return root }
            let prefix = rootPath == "/" ? "/" : rootPath + "/"
            if path.hasPrefix(prefix) {
                relative = path.dropFirst(prefix.count)
                break
            }
        }
        guard let relative else { return nil }

        var node = root
        for component in relative.split(separator: "/") {
            guard let next = node.children.first(where: { $0.isDirectory && $0.name == component }) else { break }
            node = next
        }
        return node
    }

    /// Risolve link simbolici e firmlink come fa il kernel (a differenza di
    /// URL.resolvingSymlinksInPath, che toglie il prefisso /private).
    private static func realPath(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return normalize(String(cString: resolved))
    }

    private static func normalize(_ path: String) -> String {
        var p = path
        // Sul volume Dati FSEvents può riportare il percorso "fisico".
        let dataVolume = "/System/Volumes/Data"
        if p.hasPrefix(dataVolume + "/") { p.removeFirst(dataVolume.count) }
        while p.count > 1 && p.hasSuffix("/") { p.removeLast() }
        return p
    }
}
