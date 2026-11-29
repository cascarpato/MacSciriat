import Foundation

struct APFSSnapshot: Identifiable, Sendable {
    enum Kind: Sendable {
        case timeMachine
        case osUpdate
        case thirdParty(String)
        case other
    }

    let name: String
    let uuid: String
    let volume: String
    let purgeable: Bool
    let limitsShrink: Bool

    var id: String { uuid }

    var kind: Kind {
        if name.hasPrefix("com.apple.TimeMachine.") { return .timeMachine }
        if name.hasPrefix("com.apple.os.update-") { return .osUpdate }
        if name.hasPrefix("com.bombich.ccc") { return .thirdParty("Carbon Copy Cloner") }
        if name.localizedCaseInsensitiveContains("supercopier") || name.localizedCaseInsensitiveContains("superduper") {
            return .thirdParty("SuperDuper!")
        }
        return .other
    }

    var kindLabel: String {
        switch kind {
        case .timeMachine: L("Snapshot locale di Time Machine")
        case .osUpdate: L("Snapshot dell'aggiornamento di macOS")
        case .thirdParty(let app): L("Snapshot di \(app)")
        case .other: L("Snapshot APFS")
        }
    }

    /// "com.apple.TimeMachine.2026-11-28-101010.local" → "2026-11-28-101010" (formato di tmutil).
    var timeMachineDateString: String? {
        guard case .timeMachine = kind else { return nil }
        let trimmed = name.replacingOccurrences(of: "com.apple.TimeMachine.", with: "")
        return trimmed.split(separator: ".").first.map(String.init)
    }

    var date: Date? {
        guard let s = timeMachineDateString else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd-HHmmss"
        return f.date(from: s)
    }

    var isDeletable: Bool {
        if case .osUpdate = kind { return false }
        return true
    }
}

struct BackupItem: Identifiable, Sendable {
    let id: String
    let title: String
    let detail: String
    let url: URL
    /// nil = non leggibile (serve l'Accesso completo al disco)
    let size: Int64?
    let date: Date?
    let canTrash: Bool
}

@MainActor
final class TimeMachineModel: ObservableObject {
    @Published var snapshots: [APFSSnapshot] = []
    @Published var destinations: [BackupItem] = []
    @Published var bundles: [BackupItem] = []
    @Published var deviceBackups: [BackupItem] = []
    @Published var deviceBackupsReadable = true
    @Published var hasDestinations = false
    @Published var purgeable: Int64 = 0
    @Published var isLoading = false
    @Published var busy = false
    @Published var message: String?
    @Published var lastUpdate: Date?

    var timeMachineSnapshots: [APFSSnapshot] {
        snapshots.filter { if case .timeMachine = $0.kind { true } else { false } }
    }

    func refresh() {
        isLoading = true
        Task.detached(priority: .userInitiated) { [weak self] in
            let result = Self.load()
            await self?.apply(result)
        }
    }

    private struct LoadResult: Sendable {
        var snapshots: [APFSSnapshot] = []
        var destinations: [BackupItem] = []
        var hasDestinations = false
        var bundles: [BackupItem] = []
        var deviceBackups: [BackupItem] = []
        var deviceBackupsReadable = true
        var purgeable: Int64 = 0
    }

    private func apply(_ r: LoadResult) {
        snapshots = r.snapshots
        destinations = r.destinations
        hasDestinations = r.hasDestinations
        bundles = r.bundles
        deviceBackups = r.deviceBackups
        deviceBackupsReadable = r.deviceBackupsReadable
        purgeable = r.purgeable
        isLoading = false
        lastUpdate = Date()
    }

    // MARK: - Lettura

    nonisolated private static func load() -> LoadResult {
        var r = LoadResult()
        r.snapshots = ["/", "/System/Volumes/Data"].flatMap(listSnapshots(volume:))
        (r.destinations, r.hasDestinations) = loadDestinations()
        r.bundles = findBackupBundles(excluding: Set(r.destinations.map(\.url.path)))
        (r.deviceBackups, r.deviceBackupsReadable) = loadDeviceBackups()

        // Spazio che macOS può liberare da solo (snapshot eliminabili, cache di iCloud, ecc.).
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        if let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys),
           let available = v.volumeAvailableCapacity, let important = v.volumeAvailableCapacityForImportantUsage {
            r.purgeable = max(0, important - Int64(available))
        }
        return r
    }

    nonisolated private static func listSnapshots(volume: String) -> [APFSSnapshot] {
        guard let plist = Shell.plist("/usr/sbin/diskutil", ["apfs", "listSnapshots", "-plist", volume]),
              let list = plist["Snapshots"] as? [[String: Any]] else { return [] }
        return list.compactMap { s in
            guard let name = s["SnapshotName"] as? String, let uuid = s["SnapshotUUID"] as? String else { return nil }
            return APFSSnapshot(name: name, uuid: uuid, volume: volume,
                                purgeable: s["Purgeable"] as? Bool ?? false,
                                limitsShrink: s["LimitingContainerShrink"] as? Bool ?? false)
        }
    }

    nonisolated private static func loadDestinations() -> ([BackupItem], Bool) {
        guard let plist = Shell.plist("/usr/bin/tmutil", ["destinationinfo", "-X"]),
              let list = plist["Destinations"] as? [[String: Any]], !list.isEmpty else { return ([], false) }
        let items: [BackupItem] = list.map { d in
            let name = d["Name"] as? String ?? L("Disco di backup")
            let network = (d["Kind"] as? String) == "Network"
            let mount = d["MountPoint"] as? String
            var used: Int64?
            if let mount {
                let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityKey]
                if let v = try? URL(fileURLWithPath: mount).resourceValues(forKeys: keys),
                   let total = v.volumeTotalCapacity, let free = v.volumeAvailableCapacity {
                    used = Int64(total - free)
                }
            }
            return BackupItem(
                id: "dest:" + (d["ID"] as? String ?? name), title: name,
                detail: mount.map { network ? L("Destinazione di rete · montata in \($0)") : L("Destinazione locale · montata in \($0)") }
                    ?? (network ? L("Destinazione di rete · non collegata") : L("Destinazione locale · non collegata")),
                url: URL(fileURLWithPath: mount ?? "/Volumes"), size: used, date: nil, canTrash: false)
        }
        return (items, true)
    }

    /// Backup di Time Machine su dischi collegati (formato vecchio o immagini disco).
    nonisolated private static func findBackupBundles(excluding: Set<String>) -> [BackupItem] {
        let fm = FileManager.default
        let volumes = (try? fm.contentsOfDirectory(at: URL(fileURLWithPath: "/Volumes"), includingPropertiesForKeys: nil)) ?? []
        var result: [BackupItem] = []
        for volume in volumes where !excluding.contains(volume.path) {
            let items = (try? fm.contentsOfDirectory(at: volume, includingPropertiesForKeys: nil)) ?? []
            for item in items {
                let name = item.lastPathComponent
                let kind: String
                if name == "Backups.backupdb" { kind = L("Backup Time Machine (formato HFS+)") }
                else if item.pathExtension == "backupbundle" { kind = L("Immagine di backup Time Machine") }
                else if item.pathExtension == "sparsebundle" { kind = L("Immagine disco (spesso backup Time Machine di rete)") }
                else { continue }
                result.append(BackupItem(
                    id: "bundle:" + item.path, title: "\(volume.lastPathComponent) › \(name)", detail: kind,
                    url: item, size: DiskScanner.directorySize(item), date: nil, canTrash: false))
            }
        }
        return result
    }

    /// Backup locali di iPhone/iPad fatti dal Finder.
    nonisolated private static func loadDeviceBackups() -> ([BackupItem], Bool) {
        let fm = FileManager.default
        let root = fm.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/MobileSync/Backup", isDirectory: true)
        guard fm.fileExists(atPath: root.path) else { return ([], true) }
        guard let dirs = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil,
                                                     options: .skipsHiddenFiles) else { return ([], false) }
        let items: [BackupItem] = dirs.map { dir in
            let info = NSDictionary(contentsOf: dir.appendingPathComponent("Info.plist")) as? [String: Any]
            let device = info?["Device Name"] as? String ?? dir.lastPathComponent
            let product = info?["Product Name"] as? String
            let version = info?["Product Version"] as? String
            return BackupItem(
                id: "ios:" + dir.path, title: device,
                detail: [product, version.map { "iOS \($0)" }].compactMap { $0 }.joined(separator: " · "),
                url: dir, size: DiskScanner.directorySize(dir),
                date: info?["Last Backup Date"] as? Date, canTrash: true)
        }
        return (items.sorted { ($0.size ?? 0) > ($1.size ?? 0) }, true)
    }

    // MARK: - Azioni

    func delete(_ snapshot: APFSSnapshot) {
        perform(L("Eliminazione di «\(snapshot.name)»")) {
            if let date = snapshot.timeMachineDateString {
                return Self.runWithAdminFallback("/usr/bin/tmutil", ["deletelocalsnapshots", date])
            }
            return Self.runWithAdminFallback("/usr/sbin/diskutil",
                                             ["apfs", "deleteSnapshot", snapshot.volume, "-uuid", snapshot.uuid])
        }
    }

    func deleteAllTimeMachineSnapshots() {
        perform(L("Eliminazione degli snapshot locali di Time Machine")) {
            Self.runWithAdminFallback("/usr/bin/tmutil", ["deletelocalsnapshots", "/"])
        }
    }

    /// Chiede a macOS di liberare quanto più spazio possibile dagli snapshot eliminabili.
    func thinSnapshots() {
        perform(L("Riduzione degli snapshot")) {
            Self.runWithAdminFallback("/usr/bin/tmutil", ["thinlocalsnapshots", "/", "999999999999", "4"])
        }
    }

    func trash(_ item: BackupItem) {
        perform(L("Spostamento nel Cestino di «\(item.title)»")) {
            do {
                try FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
                return (0, "")
            } catch {
                return (1, error.localizedDescription)
            }
        }
    }

    private func perform(_ title: String, _ work: @escaping @Sendable () -> (status: Int32, output: String)) {
        busy = true
        Task.detached(priority: .userInitiated) { [weak self] in
            let result = work()
            await self?.finish(title, result)
        }
    }

    private func finish(_ title: String, _ result: (status: Int32, output: String)) {
        busy = false
        let output = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
        if result.status == 0 {
            message = L("\(title): completata.") + (output.isEmpty ? "" : "\n\n\(output)")
        } else if output.contains("-128") {
            message = L("\(title): annullata.")
        } else {
            message = L("\(title) non riuscita:\n\(output)")
        }
        refresh()
    }

    /// Prova senza privilegi; se il sistema li richiede, ripete chiedendo la password.
    nonisolated private static func runWithAdminFallback(_ exe: String, _ args: [String]) -> (status: Int32, output: String) {
        let first = Shell.run(exe, args)
        if first.status == 0 { return first }
        let needsRoot = ["permission", "privilege", "root", "not permitted", "must be run as"]
            .contains { first.output.localizedCaseInsensitiveContains($0) }
        return needsRoot ? Shell.runAsAdmin(exe, args) : first
    }
}
