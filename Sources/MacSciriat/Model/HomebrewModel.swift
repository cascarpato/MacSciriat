import Foundation

/// Formula Homebrew installata (programma a riga di comando o libreria in Cellar).
struct BrewFormula: Identifiable, Sendable {
    /// Nome completo, con il tap se non è homebrew/core (es. «utente/tap/nome»).
    let name: String
    /// Nome della cartella in Cellar.
    let shortName: String
    let desc: String
    let versions: [String]
    let installedOnRequest: Bool
    let outdated: Bool
    let pinned: Bool
    let dependencies: [String]
    var dependents: [String] = []
    var sizeBytes: Int64 = 0
    var installedAt: Date?

    var id: String { name }
    var versionLabel: String { versions.joined(separator: ", ") }
}

/// Cask Homebrew installato (di solito un'app in /Applications).
struct BrewCask: Identifiable, Sendable {
    let token: String
    let name: String
    let desc: String
    let version: String
    let outdated: Bool
    let autoUpdates: Bool
    /// Percorsi installati dal cask fuori dal Caskroom (es. /Applications/Nome.app).
    let appPaths: [String]
    var sizeBytes: Int64 = 0
    var installedAt: Date?

    var id: String { token }
}

/// Cosa eliminerebbe `brew cleanup --prune=all`, diviso per tipo.
struct BrewCleanupPlan: Sendable {
    var oldVersions: [URL] = []
    var downloads: [URL] = []
    var other: [URL] = []
    var oldVersionsSize: Int64 = 0
    var downloadsSize: Int64 = 0
    var otherSize: Int64 = 0

    var totalSize: Int64 { oldVersionsSize + downloadsSize + otherSize }
    var isEmpty: Bool { oldVersions.isEmpty && downloads.isEmpty && other.isEmpty }
}

enum BrewParser {
    static func packages(from data: Data) -> (formulae: [BrewFormula], casks: [BrewCask]) {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return ([], []) }
        var formulae = (obj["formulae"] as? [[String: Any]] ?? []).compactMap { f -> BrewFormula? in
            guard let short = f["name"] as? String else { return nil }
            let name = f["full_name"] as? String ?? short
            let installed = f["installed"] as? [[String: Any]] ?? []
            guard !installed.isEmpty else { return nil }
            let deps = installed.flatMap { i in
                (i["runtime_dependencies"] as? [[String: Any]] ?? []).compactMap { $0["full_name"] as? String }
            }
            let times = installed.compactMap { ($0["time"] as? NSNumber)?.doubleValue }
            return BrewFormula(
                name: name, shortName: short, desc: f["desc"] as? String ?? "",
                versions: installed.compactMap { $0["version"] as? String },
                installedOnRequest: installed.contains { $0["installed_on_request"] as? Bool == true },
                outdated: f["outdated"] as? Bool ?? false, pinned: f["pinned"] as? Bool ?? false,
                dependencies: Array(Set(deps)).sorted(),
                installedAt: times.max().map(Date.init(timeIntervalSince1970:)))
        }
        // Chi dipende da chi: serve per non proporre di disinstallare una libreria ancora usata.
        var dependents: [String: [String]] = [:]
        for f in formulae {
            for d in f.dependencies { dependents[d, default: []].append(f.name) }
        }
        for i in formulae.indices {
            formulae[i].dependents = (dependents[formulae[i].name] ?? []).sorted()
        }

        let casks = (obj["casks"] as? [[String: Any]] ?? []).compactMap { c -> BrewCask? in
            guard let token = c["token"] as? String, let version = c["installed"] as? String else { return nil }
            let names = c["name"] as? [String] ?? []
            return BrewCask(
                token: token, name: names.first ?? token, desc: c["desc"] as? String ?? "",
                version: version, outdated: c["outdated"] as? Bool ?? false,
                autoUpdates: c["auto_updates"] as? Bool ?? false,
                appPaths: appPaths(c["artifacts"] as? [Any] ?? []),
                installedAt: (c["installed_time"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) })
        }
        return (formulae, casks)
    }

    /// Le app installate da un cask: `{"app": ["Nome.app", {"target": "/Applications/Altro.app"}]}`.
    static func appPaths(_ artifacts: [Any]) -> [String] {
        artifacts.compactMap { $0 as? [String: Any] }.flatMap { artifact -> [String] in
            guard let apps = artifact["app"] as? [Any] else { return [] }
            // Formato `{"app": ["Nome.app"], "target": "/Applications/Altro.app"}` delle versioni più recenti.
            if let target = artifact["target"] as? String { return [target] }
            var result: [String] = []
            for (i, item) in apps.enumerated() {
                if let name = item as? String {
                    // Se l'elemento successivo è un dizionario con target, vale quello.
                    if i + 1 < apps.count, let opts = apps[i + 1] as? [String: Any], let target = opts["target"] as? String {
                        result.append(target.hasPrefix("/") ? target : "/Applications/" + target)
                    } else {
                        result.append("/Applications/" + name)
                    }
                }
            }
            return result
        }
    }

    /// Righe `Would remove: /percorso (12 files, 3.4MB)` di `brew cleanup --dry-run`.
    static func cleanupPaths(from output: String) -> [URL] {
        output.split(separator: "\n").compactMap { line -> URL? in
            guard line.hasPrefix("Would remove: ") else { return nil }
            var path = line.dropFirst("Would remove: ".count)
            if path.hasSuffix(")"), let open = path.range(of: " (", options: .backwards) {
                path = path[..<open.lowerBound]
            }
            return path.hasPrefix("/") ? URL(fileURLWithPath: String(path)) : nil
        }
    }

    /// Nomi elencati da `brew autoremove --dry-run` dopo «==> Would autoremove N unneeded formulae:».
    static func autoremoveNames(from output: String) -> [String] {
        var names: [String] = []
        var inList = false
        for line in output.split(separator: "\n").map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if line.hasPrefix("==>") { inList = line.contains("autoremove"); continue }
            if inList, !line.isEmpty, !line.contains(" ") { names.append(line) }
        }
        return names
    }

    static func classify(_ paths: [URL], cache: String) -> BrewCleanupPlan {
        var plan = BrewCleanupPlan()
        for url in paths {
            let p = url.path
            if p.contains("/Cellar/") || p.contains("/Caskroom/") { plan.oldVersions.append(url) }
            else if !cache.isEmpty, p.hasPrefix(cache) { plan.downloads.append(url) }
            else { plan.other.append(url) }
        }
        return plan
    }
}

@MainActor
final class HomebrewModel: ObservableObject {
    enum Availability { case unknown, available(version: String), missing }

    @Published var availability: Availability = .unknown
    @Published var formulae: [BrewFormula] = []
    @Published var casks: [BrewCask] = []
    @Published var cleanup: BrewCleanupPlan?
    @Published var unneeded: [String] = []
    @Published var cacheSize: Int64 = 0
    @Published var isLoading = false
    @Published var isLoadingCleanup = false
    @Published var busy = false
    @Published var message: String?
    @Published var lastUpdate: Date?

    var formulaeSize: Int64 { formulae.reduce(0) { $0 + $1.sizeBytes } }
    var casksSize: Int64 { casks.reduce(0) { $0 + $1.sizeBytes } }
    var unneededSize: Int64 {
        let set = Set(unneeded)
        return formulae.filter { set.contains($0.name) }.reduce(0) { $0 + $1.sizeBytes }
    }

    nonisolated static let brewPath: String? = ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"]
        .first { FileManager.default.isExecutableFile(atPath: $0) }

    /// Esegue brew senza aggiornamenti automatici né suggerimenti, che renderebbero lente e rumorose le letture.
    nonisolated static func brew(_ args: [String], includeStderr: Bool = true) -> (status: Int32, output: String) {
        guard let brew = brewPath else { return (-1, L("Homebrew non è installato.")) }
        let env = ["HOMEBREW_NO_AUTO_UPDATE=1", "HOMEBREW_NO_ENV_HINTS=1", "HOMEBREW_NO_COLOR=1",
                   "HOMEBREW_NO_AUTOREMOVE=1", "HOMEBREW_NO_INSTALL_CLEANUP=1"]
        return Shell.run("/usr/bin/env", env + [brew] + args, includeStderr: includeStderr)
    }

    func refresh() {
        guard !isLoading else { return }
        isLoading = true
        Task.detached(priority: .userInitiated) { [weak self] in
            let result = Self.loadPackages()
            await self?.apply(result)
        }
    }

    private struct Packages: Sendable {
        var version: String?
        var formulae: [BrewFormula] = []
        var casks: [BrewCask] = []
        var cachePath = ""
        var cacheSize: Int64 = 0
    }

    nonisolated private static func loadPackages() -> Packages {
        var r = Packages()
        let version = brew(["--version"], includeStderr: false)
        guard version.status == 0 else { return r }
        r.version = version.output.split(separator: "\n").first.map { $0.replacingOccurrences(of: "Homebrew ", with: "") }
            .map { String($0.split(separator: "-").first ?? Substring($0)) } ?? ""

        let info = brew(["info", "--json=v2", "--installed"], includeStderr: false)
        let (formulae, casks) = BrewParser.packages(from: Data(info.output.utf8))
        let cellar = brew(["--cellar"], includeStderr: false).output.trimmingCharacters(in: .whitespacesAndNewlines)
        let caskroom = brew(["--caskroom"], includeStderr: false).output.trimmingCharacters(in: .whitespacesAndNewlines)
        r.cachePath = brew(["--cache"], includeStderr: false).output.trimmingCharacters(in: .whitespacesAndNewlines)

        r.formulae = formulae.map { f in
            var f = f
            f.sizeBytes = DiskScanner.directorySize(URL(fileURLWithPath: cellar).appendingPathComponent(f.shortName)) ?? 0
            return f
        }
        .sorted { $0.sizeBytes != $1.sizeBytes ? $0.sizeBytes > $1.sizeBytes : $0.name < $1.name }

        r.casks = casks.map { c in
            var c = c
            let room = DiskScanner.directorySize(URL(fileURLWithPath: caskroom).appendingPathComponent(c.token)) ?? 0
            c.sizeBytes = room + c.appPaths.reduce(0) { $0 + (DiskScanner.directorySize(URL(fileURLWithPath: $1)) ?? 0) }
            return c
        }
        .sorted { $0.sizeBytes > $1.sizeBytes }

        if !r.cachePath.isEmpty {
            r.cacheSize = DiskScanner.directorySize(URL(fileURLWithPath: r.cachePath)) ?? 0
        }
        return r
    }

    private var cachePath = ""

    private func apply(_ r: Packages) {
        isLoading = false
        lastUpdate = Date()
        guard let version = r.version else {
            availability = .missing
            return
        }
        availability = .available(version: version)
        formulae = r.formulae
        casks = r.casks
        cachePath = r.cachePath
        cacheSize = r.cacheSize
        refreshCleanup()
    }

    /// Le simulazioni di cleanup e autoremove impiegano qualche secondo: arrivano dopo l'elenco dei pacchetti.
    private func refreshCleanup() {
        isLoadingCleanup = true
        let cache = cachePath
        Task.detached(priority: .utility) { [weak self] in
            let dry = Self.brew(["cleanup", "--dry-run", "--prune=all"], includeStderr: false)
            var plan = BrewParser.classify(BrewParser.cleanupPaths(from: dry.output), cache: cache)
            // Nella cache molte voci sono collegamenti simbolici ai file in downloads/: si misura il file vero, una volta sola.
            var measured = Set<String>()
            func size(_ urls: [URL]) -> Int64 {
                urls.reduce(0) { total, url in
                    let real = url.resolvingSymlinksInPath()
                    return measured.insert(real.path).inserted ? total + DiskScanner.itemSize(real) : total
                }
            }
            plan.oldVersionsSize = size(plan.oldVersions)
            plan.downloadsSize = size(plan.downloads)
            plan.otherSize = size(plan.other)
            let auto = Self.brew(["autoremove", "--dry-run"], includeStderr: false)
            let names = BrewParser.autoremoveNames(from: auto.output)
            await self?.applyCleanup(plan, unneeded: names)
        }
    }

    private func applyCleanup(_ plan: BrewCleanupPlan, unneeded names: [String]) {
        cleanup = plan
        unneeded = names
        isLoadingCleanup = false
    }

    // MARK: - Azioni

    func runCleanup(onDone: @escaping @MainActor @Sendable () -> Void) {
        let freed = cleanup?.totalSize ?? 0
        perform(L("Pulizia di Homebrew"), freed: freed, onDone: onDone) {
            Self.brew(["cleanup", "--prune=all"])
        }
    }

    func autoremove(onDone: @escaping @MainActor @Sendable () -> Void) {
        perform(L("Rimozione delle dipendenze non più necessarie"), freed: unneededSize, onDone: onDone) {
            Self.brew(["autoremove"])
        }
    }

    func uninstall(_ formula: BrewFormula, onDone: @escaping @MainActor @Sendable () -> Void) {
        perform(L("Disinstallazione di «\(formula.name)»"), freed: formula.sizeBytes, onDone: onDone) {
            Self.brew(["uninstall", "--formula", formula.name])
        }
    }

    func uninstall(_ cask: BrewCask, onDone: @escaping @MainActor @Sendable () -> Void) {
        perform(L("Disinstallazione di «\(cask.name)»"), freed: cask.sizeBytes, onDone: onDone) {
            Self.brew(["uninstall", "--cask", cask.token])
        }
    }

    private func perform(_ title: String, freed: Int64, onDone: @escaping @MainActor @Sendable () -> Void,
                         _ work: @escaping @Sendable () -> (status: Int32, output: String)) {
        busy = true
        Task.detached(priority: .userInitiated) { [weak self] in
            let result = work()
            await self?.finish(title, freed: freed, result)
            await onDone()
        }
    }

    private func finish(_ title: String, freed: Int64, _ result: (status: Int32, output: String)) {
        busy = false
        let output = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
        if result.status == 0 {
            message = freed > 0 ? L("\(title): completata. Liberati circa \(formatBytes(freed)).") : L("\(title): completata.")
        } else {
            // brew è prolisso: degli errori bastano le ultime righe.
            let tail = output.split(separator: "\n").suffix(8).joined(separator: "\n")
            message = L("\(title) non riuscita:\n\(tail)")
        }
        refresh()
    }
}
