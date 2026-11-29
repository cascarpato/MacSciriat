import AppKit
import Foundation

/// Cache di un browser: solo dati rigenerabili (mai cookie, cronologia, password, estensioni o dati dei siti).
struct BrowserCache: Identifiable, Sendable {
    struct Target: Sendable {
        let url: URL
        let size: Int64
    }

    let id: String
    let name: String
    let bundleIDs: [String]
    let targets: [Target]

    var size: Int64 { targets.reduce(0) { $0 + $1.size } }
}

/// Descrive dove ogni browser tiene le cache.
struct BrowserDefinition: Sendable {
    enum Rule: Sendable {
        /// Ogni elemento della cartella (cartella interamente di cache).
        case children(String)
        /// Sottocartelle specifiche della cartella.
        case subdirs(String, [String])
        /// Sottocartelle di ogni profilo (Default, Profile 1, …) dentro la cartella.
        case profileSubdirs(String, [String])
    }

    let id: String
    let name: String
    let bundleIDs: [String]
    let rules: [Rule]

    /// Cache condivise di tutti i browser basati su Chromium.
    static let chromiumShared = ["GrShaderCache", "ShaderCache", "GraphiteDawnCache", "GPUPersistentCache",
                                 "component_crx_cache", "extensions_crx_cache"]
    static let chromiumProfile = ["Cache", "Code Cache", "GPUCache", "DawnGraphiteCache", "DawnWebGPUCache",
                                  "Service Worker/CacheStorage", "Service Worker/ScriptCache"]

    static func chromium(_ id: String, _ name: String, bundleIDs: [String],
                         caches: String, support: String) -> BrowserDefinition {
        BrowserDefinition(id: id, name: name, bundleIDs: bundleIDs, rules: [
            .children("Library/Caches/" + caches),
            .subdirs("Library/Application Support/" + support, chromiumShared),
            .profileSubdirs("Library/Application Support/" + support, chromiumProfile),
        ])
    }

    static let all: [BrowserDefinition] = [
        chromium("chrome", "Google Chrome", bundleIDs: ["com.google.Chrome"],
                 caches: "Google/Chrome", support: "Google/Chrome"),
        chromium("chromebeta", "Google Chrome Beta", bundleIDs: ["com.google.Chrome.beta"],
                 caches: "Google/Chrome Beta", support: "Google/Chrome Beta"),
        chromium("chromecanary", "Google Chrome Canary", bundleIDs: ["com.google.Chrome.canary"],
                 caches: "Google/Chrome Canary", support: "Google/Chrome Canary"),
        chromium("chromium", "Chromium", bundleIDs: ["org.chromium.Chromium"],
                 caches: "Chromium", support: "Chromium"),
        chromium("brave", "Brave", bundleIDs: ["com.brave.Browser"],
                 caches: "BraveSoftware/Brave-Browser", support: "BraveSoftware/Brave-Browser"),
        chromium("edge", "Microsoft Edge", bundleIDs: ["com.microsoft.edgemac"],
                 caches: "Microsoft Edge", support: "Microsoft Edge"),
        chromium("arc", "Arc", bundleIDs: ["company.thebrowser.Browser"],
                 caches: "Arc", support: "Arc/User Data"),
        chromium("vivaldi", "Vivaldi", bundleIDs: ["com.vivaldi.Vivaldi"],
                 caches: "Vivaldi", support: "Vivaldi"),
        chromium("opera", "Opera", bundleIDs: ["com.operasoftware.Opera"],
                 caches: "com.operasoftware.Opera", support: "com.operasoftware.Opera"),
        BrowserDefinition(id: "firefox", name: "Firefox",
                          bundleIDs: ["org.mozilla.firefox", "org.mozilla.firefoxdeveloperedition", "org.mozilla.nightly"],
                          rules: [.children("Library/Caches/Firefox/Profiles")]),
        BrowserDefinition(id: "zen", name: "Zen", bundleIDs: ["app.zen-browser.zen"],
                          rules: [.children("Library/Caches/zen/Profiles")]),
        BrowserDefinition(id: "safari", name: "Safari", bundleIDs: ["com.apple.Safari"],
                          rules: [.children("Library/Caches/com.apple.Safari"),
                                  .children("Library/Containers/com.apple.Safari/Data/Library/Caches/com.apple.Safari")]),
    ]
}

enum BrowserCacheScanner {
    /// Profili Chromium: la cartella stessa (Opera) e Default, Profile N, Guest Profile, System Profile.
    static func profiles(in root: URL) -> [URL] {
        let fm = FileManager.default
        let children = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        let named = children.filter {
            let n = $0.lastPathComponent
            return n == "Default" || n.hasPrefix("Profile ") || n == "Guest Profile" || n == "System Profile"
        }
        return [root] + named
    }

    static func targets(for def: BrowserDefinition, home: URL) -> [URL] {
        let fm = FileManager.default
        var result: [URL] = []
        for rule in def.rules {
            switch rule {
            case .children(let path):
                let dir = home.appendingPathComponent(path, isDirectory: true)
                result += (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
            case .subdirs(let path, let names):
                let dir = home.appendingPathComponent(path, isDirectory: true)
                result += names.map { dir.appendingPathComponent($0, isDirectory: true) }
            case .profileSubdirs(let path, let names):
                let dir = home.appendingPathComponent(path, isDirectory: true)
                for profile in profiles(in: dir) {
                    result += names.map { profile.appendingPathComponent($0, isDirectory: true) }
                }
            }
        }
        // Solo ciò che esiste, senza duplicati.
        var seen = Set<String>()
        return result.filter { fm.fileExists(atPath: $0.path) && seen.insert($0.standardizedFileURL.path).inserted }
    }

    static func scan(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                     definitions: [BrowserDefinition] = BrowserDefinition.all) -> [BrowserCache] {
        definitions.compactMap { def in
            let targets = targets(for: def, home: home).map {
                BrowserCache.Target(url: $0, size: DiskScanner.itemSize($0))
            }
            guard !targets.isEmpty else { return nil }
            return BrowserCache(id: def.id, name: def.name, bundleIDs: def.bundleIDs, targets: targets)
        }
        .sorted { $0.size > $1.size }
    }

    /// Sposta nel Cestino le cartelle di cache; restituisce quante non è stato possibile spostare.
    static func trash(_ cache: BrowserCache) -> Int {
        var failures = 0
        for target in cache.targets {
            do { try FileManager.default.trashItem(at: target.url, resultingItemURL: nil) } catch { failures += 1 }
        }
        return failures
    }
}

@MainActor
final class BrowserCachesModel: ObservableObject {
    @Published var browsers: [BrowserCache] = []
    @Published var running: Set<String> = []
    @Published var isLoading = false
    @Published var busy: Set<String> = []
    @Published var message: String?
    @Published var lastUpdate: Date?

    private var observers: [NSObjectProtocol] = []

    init() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateRunning() }
            })
        }
        updateRunning()
    }

    var totalSize: Int64 { browsers.reduce(0) { $0 + $1.size } }

    /// Parte non già contata in «Cache delle app» (~/Library/Caches).
    var sizeOutsideLibraryCaches: Int64 {
        let caches = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches").path + "/"
        return browsers.flatMap(\.targets).filter { !$0.url.path.hasPrefix(caches) }.reduce(0) { $0 + $1.size }
    }

    func isRunning(_ b: BrowserCache) -> Bool { !running.isDisjoint(with: b.bundleIDs) }

    func updateRunning() {
        let ids = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let all = Set(BrowserDefinition.all.flatMap(\.bundleIDs))
        running = ids.intersection(all)
    }

    func refresh() {
        isLoading = true
        updateRunning()
        Task.detached(priority: .utility) { [weak self] in
            let result = BrowserCacheScanner.scan()
            await self?.apply(result)
        }
    }

    private func apply(_ result: [BrowserCache]) {
        browsers = result
        isLoading = false
        lastUpdate = Date()
    }

    /// Chiede al browser di chiudersi normalmente (salva schede e sessione).
    func quit(_ b: BrowserCache) {
        NSWorkspace.shared.runningApplications
            .filter { $0.bundleIdentifier.map(b.bundleIDs.contains) ?? false }
            .forEach { $0.terminate() }
    }

    func clean(_ b: BrowserCache, onDone: @escaping @MainActor @Sendable () -> Void) {
        updateRunning()
        guard !isRunning(b) else {
            message = L("Chiudi \(b.name) prima di pulirne la cache.")
            return
        }
        busy.insert(b.id)
        Task.detached(priority: .userInitiated) { [weak self] in
            let failures = BrowserCacheScanner.trash(b)
            await self?.finishClean(b, failures: failures, onDone: onDone)
        }
    }

    private func finishClean(_ b: BrowserCache, failures: Int, onDone: @MainActor @Sendable () -> Void) {
        busy.remove(b.id)
        message = failures == 0
            ? L("Cache di \(b.name) spostata nel Cestino. Svuota il Cestino per liberare lo spazio.")
            : L("Cache di \(b.name): \(failures) cartelle non spostate (protette o in uso).")
        refresh()
        onDone()
    }
}
