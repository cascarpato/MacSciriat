import Foundation

/// Stato di avanzamento condiviso tra il thread di scansione e la UI.
final class ScanProgress: @unchecked Sendable {
    struct Snapshot {
        var files: Int
        var bytes: Int64
        var currentPath: String
    }

    private let lock = NSLock()
    private var files = 0
    private var bytes: Int64 = 0
    private var currentPath = ""
    private var cancelled = false

    var isCancelled: Bool {
        lock.lock(); defer { lock.unlock() }
        return cancelled
    }

    func cancel() {
        lock.lock(); cancelled = true; lock.unlock()
    }

    func add(files f: Int, bytes b: Int64) {
        lock.lock(); files += f; bytes += b; lock.unlock()
    }

    func setCurrent(_ path: String) {
        lock.lock(); currentPath = path; lock.unlock()
    }

    func snapshot() -> Snapshot {
        lock.lock(); defer { lock.unlock() }
        return Snapshot(files: files, bytes: bytes, currentPath: currentPath)
    }
}

/// Ricorda a quale percorso è attribuito ogni file con più collegamenti fisici (hardlink),
/// così lo spazio viene contato una volta sola anche se il file compare in più cartelle.
final class HardLinkRegistry: @unchecked Sendable {
    private struct FileID: Hashable {
        let device: UInt64
        let inode: UInt64
    }

    private let lock = NSLock()
    private var owners: [FileID: String] = [:]

    /// true se lo spazio del file va contato in questo percorso.
    func claim(_ url: URL) -> Bool {
        var st = stat()
        guard lstat(url.path, &st) == 0 else { return true }
        let id = FileID(device: UInt64(st.st_dev), inode: UInt64(st.st_ino))
        let path = url.path
        lock.lock()
        defer { lock.unlock() }
        guard let owner = owners[id] else {
            owners[id] = path
            return true
        }
        if owner == path { return true }
        // Il collegamento che lo "possedeva" è stato eliminato: ora conta qui.
        if lstat(owner, &st) != 0 {
            owners[id] = path
            return true
        }
        return false
    }
}

enum DiskScanner {
    private static let keys: [URLResourceKey] = [
        .isDirectoryKey, .isSymbolicLinkKey, .linkCountKey,
        .totalFileAllocatedSizeKey, .fileAllocatedSizeKey,
    ]

    /// Spazio di un file; 0 se è un collegamento fisico già contato altrove.
    private static func fileSize(_ item: URL, _ values: URLResourceValues?, links: HardLinkRegistry) -> Int64 {
        if let count = values?.linkCount, count > 1, !links.claim(item) { return 0 }
        return Int64(values?.totalFileAllocatedSize ?? values?.fileAllocatedSize ?? 0)
    }
    private static let keySet = Set(keys)

    /// Percorsi da non attraversare: altri volumi, pseudo-filesystem e i firmlink
    /// di /System/Volumes che farebbero contare due volte il volume Dati.
    private static let skippedPaths: Set<String> = [
        "/System/Volumes", "/Volumes", "/dev", "/net", "/home", "/Network", "/cores",
    ]

    static func scan(url: URL, progress: ScanProgress, links: HardLinkRegistry = HardLinkRegistry()) -> FileNode {
        let name = FileManager.default.displayName(atPath: url.path)
        let root = FileNode(url: url, name: name.isEmpty ? url.path : name, isDirectory: true)
        scanDirectory(root, progress: progress, links: links)
        return root
    }

    /// Elemento letto da una cartella durante un aggiornamento incrementale.
    struct ListingEntry: Sendable {
        let name: String
        let isDirectory: Bool
        let size: Int64
        /// Sottoalbero già scansionato, solo per le cartelle nuove.
        let subtree: FileNode?
    }

    /// Rilegge il solo contenuto diretto di una cartella. Le sottocartelle già note
    /// non vengono riscansionate (FSEvents segnala a parte le loro modifiche);
    /// quelle nuove vengono scansionate per intero. Restituisce nil se la cartella non è leggibile.
    static func refreshListing(of url: URL, knownDirectories: Set<String>,
                               links: HardLinkRegistry = HardLinkRegistry()) -> [ListingEntry]? {
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: url, includingPropertiesForKeys: keys, options: []
        ) else { return nil }

        var entries: [ListingEntry] = []
        entries.reserveCapacity(items.count)
        for item in items {
            let values = try? item.resourceValues(forKeys: keySet)
            let isLink = values?.isSymbolicLink ?? false
            let isDir = (values?.isDirectory ?? false) && !isLink
            let name = item.lastPathComponent
            if isDir {
                if skippedPaths.contains(item.path) { continue }
                var subtree: FileNode?
                if !knownDirectories.contains(name) {
                    let node = FileNode(url: item, name: name, isDirectory: true)
                    scanDirectory(node, progress: ScanProgress(), links: links)
                    subtree = node
                }
                entries.append(ListingEntry(name: name, isDirectory: true, size: subtree?.size ?? 0, subtree: subtree))
            } else {
                let size = fileSize(item, values, links: links)
                entries.append(ListingEntry(name: name, isDirectory: false, size: size, subtree: nil))
            }
        }
        return entries
    }

    private static func scanDirectory(_ node: FileNode, progress: ScanProgress, links: HardLinkRegistry) {
        if progress.isCancelled { return }
        progress.setCurrent(node.url.path)

        guard let items = try? FileManager.default.contentsOfDirectory(
            at: node.url, includingPropertiesForKeys: keys, options: []
        ) else {
            node.isUnreadable = true
            return
        }

        var total: Int64 = 0
        var count = 0
        var kids: [FileNode] = []
        kids.reserveCapacity(items.count)
        var pendingFiles = 0
        var pendingBytes: Int64 = 0

        for item in items {
            if progress.isCancelled { break }
            let values = try? item.resourceValues(forKeys: keySet)
            let isLink = values?.isSymbolicLink ?? false
            let isDir = (values?.isDirectory ?? false) && !isLink

            if isDir {
                if skippedPaths.contains(item.path) { continue }
                let child = FileNode(url: item, name: item.lastPathComponent, isDirectory: true)
                child.parent = node
                scanDirectory(child, progress: progress, links: links)
                total += child.size
                count += child.itemCount
                kids.append(child)
            } else {
                let size = fileSize(item, values, links: links)
                let child = FileNode(url: item, name: item.lastPathComponent, isDirectory: false,
                                     size: size, itemCount: 1)
                child.parent = node
                total += size
                count += 1
                kids.append(child)
                pendingFiles += 1
                pendingBytes += size
            }
        }
        progress.add(files: pendingFiles, bytes: pendingBytes)

        kids.sort { $0.size > $1.size }
        node.children = kids
        node.size = total
        node.itemCount = count
    }

    /// Esiste ancora sul disco? (lstat: i link simbolici rotti contano come presenti)
    static func exists(_ url: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: url.path)) != nil
    }

    /// I file più grandi dell'albero, in ordine decrescente.
    static func largestFiles(in root: FileNode, minSize: Int64, limit: Int) -> [FileNode] {
        var result: [FileNode] = []
        var stack: [FileNode] = [root]
        while let node = stack.popLast() {
            for child in node.children {
                if child.isDirectory {
                    if child.size >= minSize { stack.append(child) }
                } else if child.size >= minSize {
                    result.append(child)
                }
            }
        }
        result.sort { $0.size > $1.size }
        return Array(result.prefix(limit))
    }

    /// Spazio occupato da una cartella (nil se non esiste). I file con più collegamenti fisici (hardlink) sono contati una volta sola.
    static func directorySize(_ url: URL) -> Int64? {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else {
            return nil
        }
        let sizeKeys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .linkCountKey, .isDirectoryKey,
                                          .fileResourceIdentifierKey]
        guard let enumerator = FileManager.default.enumerator(
            at: url, includingPropertiesForKeys: sizeKeys, options: [],
            errorHandler: { _, _ in true }
        ) else { return 0 }

        var total: Int64 = 0
        var seenLinks = Set<AnyHashable>()
        let set = Set(sizeKeys)
        while let item = enumerator.nextObject() as? URL {
            let v = try? item.resourceValues(forKeys: set)
            if let links = v?.linkCount, links > 1, v?.isDirectory != true,
               let id = v?.fileResourceIdentifier as? AnyHashable, !seenLinks.insert(id).inserted {
                continue
            }
            total += Int64(v?.totalFileAllocatedSize ?? v?.fileAllocatedSize ?? 0)
        }
        return total
    }

    /// Spazio occupato da un file o da una cartella.
    static func itemSize(_ url: URL) -> Int64 {
        if let dir = directorySize(url) { return dir }
        let v = try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey])
        return Int64(v?.totalFileAllocatedSize ?? v?.fileAllocatedSize ?? 0)
    }
}

struct VolumeInfo {
    let name: String
    let total: Int64
    let available: Int64
    var used: Int64 { max(0, total - available) }

    static func forURL(_ url: URL) -> VolumeInfo? {
        let keys: Set<URLResourceKey> = [
            .volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey,
        ]
        guard let v = try? url.resourceValues(forKeys: keys), let total = v.volumeTotalCapacity else {
            return nil
        }
        return VolumeInfo(
            name: v.volumeName ?? L("Disco"),
            total: Int64(total),
            available: v.volumeAvailableCapacityForImportantUsage ?? 0
        )
    }
}

func formatBytes(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}
