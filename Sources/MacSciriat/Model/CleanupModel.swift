import AppKit
import Foundation

struct CleanupCategory: Identifiable, Sendable {
    enum Action: Sendable {
        /// Sposta il contenuto della cartella nel Cestino.
        case trashContents
        /// Svuota il Cestino tramite il Finder (definitivo).
        case emptyTrash
        /// Solo da rivedere manualmente (es. Download).
        case review
    }

    enum Group: Sendable {
        case general, developer
    }

    let id: String
    let title: String
    let detail: String
    let icon: String
    let url: URL
    let action: Action
    var group: Group = .general
    /// Comando ufficiale di pulizia, usato al posto del Cestino se lo strumento è installato.
    /// Elimina definitivamente (es. «brew cleanup»).
    var command: [String]? = nil

    static func all() -> [CleanupCategory] {
        general + developer()
    }

    private static var home: URL { FileManager.default.homeDirectoryForCurrentUser }
    private static func p(_ path: String) -> URL { home.appendingPathComponent(path, isDirectory: true) }

    static var general: [CleanupCategory] {
        [
            .init(id: "trash", title: L("Cestino"),
                  detail: L("Gli elementi nel Cestino occupano ancora spazio finché non lo svuoti."),
                  icon: "trash", url: p(".Trash"), action: .emptyTrash),
            .init(id: "caches", title: L("Cache delle app"),
                  detail: L("File temporanei ricreati automaticamente dalle app quando servono (include varie cache sotto elencate)."),
                  icon: "archivebox", url: p("Library/Caches"), action: .trashContents),
            .init(id: "logs", title: L("Log utente"),
                  detail: L("Registri diagnostici delle applicazioni."),
                  icon: "doc.text", url: p("Library/Logs"), action: .trashContents),
            .init(id: "derived", title: L("Xcode DerivedData"),
                  detail: L("Build intermedie di Xcode, rigenerate alla prossima compilazione."),
                  icon: "hammer", url: p("Library/Developer/Xcode/DerivedData"), action: .trashContents),
            .init(id: "archives", title: L("Xcode Archives"),
                  detail: L("Archivi delle build distribuite. Conservali se ti servono i dSYM."),
                  icon: "shippingbox", url: p("Library/Developer/Xcode/Archives"), action: .trashContents),
            .init(id: "devicesupport", title: L("iOS DeviceSupport"),
                  detail: L("Simboli di debug per i dispositivi collegati in passato."),
                  icon: "iphone", url: p("Library/Developer/Xcode/iOS DeviceSupport"), action: .trashContents),
            .init(id: "simcaches", title: L("Cache Simulatori"),
                  detail: L("Cache di CoreSimulator."),
                  icon: "ipad.and.iphone", url: p("Library/Developer/CoreSimulator/Caches"), action: .trashContents),
            .init(id: "downloads", title: L("Download"),
                  detail: L("Spesso contiene installer e file dimenticati. Da rivedere a mano."),
                  icon: "arrow.down.circle", url: p("Downloads"), action: .review),
        ]
    }

    /// Cartella cache XDG (~/.cache o $XDG_CACHE_HOME).
    static var xdgCache: URL {
        if let x = ProcessInfo.processInfo.environment["XDG_CACHE_HOME"], !x.isEmpty {
            return URL(fileURLWithPath: x, isDirectory: true)
        }
        return p(".cache")
    }

    static func developer() -> [CleanupCategory] {
        let env = ProcessInfo.processInfo.environment
        func envURL(_ key: String) -> URL? {
            env[key].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) }
        }
        func dev(_ id: String, _ title: String.LocalizationValue, _ detail: String.LocalizationValue, _ url: URL,
                 icon: String = "hammer.circle", command: [String]? = nil) -> CleanupCategory {
            CleanupCategory(id: id, title: String(localized: title), detail: String(localized: detail), icon: icon, url: url,
                            action: .trashContents, group: .developer, command: command)
        }
        let xdg = xdgCache
        var list: [CleanupCategory] = [
            dev("uv", "Cache uv", "Pacchetti Python scaricati e compilati da uv. Gli ambienti virtuali esistenti continuano a funzionare.",
                envURL("UV_CACHE_DIR") ?? xdg.appendingPathComponent("uv"), icon: "bolt.circle"),
            dev("pip", "Cache pip", "Pacchetti Python scaricati da pip.",
                envURL("PIP_CACHE_DIR") ?? p("Library/Caches/pip"), icon: "bolt.circle"),
            dev("poetry", "Cache Poetry", "Pacchetti e ambienti virtuali di Poetry.", p("Library/Caches/pypoetry"), icon: "bolt.circle"),
            dev("precommit", "Cache pre-commit", "Ambienti degli hook di pre-commit.", xdg.appendingPathComponent("pre-commit")),
            dev("conda", "Pacchetti conda", "Pacchetti scaricati da conda/mamba (non gli ambienti).", p("miniconda3/pkgs"), icon: "bolt.circle"),
            dev("anaconda", "Pacchetti Anaconda", "Pacchetti scaricati da Anaconda (non gli ambienti).", p("anaconda3/pkgs"), icon: "bolt.circle"),
            dev("mamba", "Pacchetti micromamba", "Pacchetti scaricati da micromamba.", p("micromamba/pkgs"), icon: "bolt.circle"),
            dev("npm", "Cache npm", "Pacchetti scaricati da npm, riscaricabili.",
                envURL("npm_config_cache").map { $0.appendingPathComponent("_cacache") } ?? p(".npm/_cacache"), icon: "shippingbox.circle"),
            dev("npx", "Pacchetti npx", "Pacchetti scaricati al volo da npx.", p(".npm/_npx"), icon: "shippingbox.circle"),
            dev("pnpm", "Store pnpm", "Pacchetti di pnpm: vengono riscaricati al prossimo «pnpm install».",
                p("Library/pnpm/store"), icon: "shippingbox.circle"),
            dev("pnpmcache", "Cache pnpm", "Metadati dei pacchetti di pnpm.", p("Library/Caches/pnpm"), icon: "shippingbox.circle"),
            dev("yarn", "Cache Yarn", "Pacchetti scaricati da Yarn.", p("Library/Caches/Yarn"), icon: "shippingbox.circle"),
            dev("bun", "Cache Bun", "Pacchetti scaricati da Bun.", p(".bun/install/cache"), icon: "shippingbox.circle"),
            dev("deno", "Cache Deno", "Moduli scaricati da Deno.", envURL("DENO_DIR") ?? p("Library/Caches/deno"), icon: "shippingbox.circle"),
            dev("nodegyp", "Header node-gyp", "Header di Node.js per compilare moduli nativi.", p("Library/Caches/node-gyp"), icon: "shippingbox.circle"),
            dev("typescript", "Cache TypeScript", "Definizioni di tipi scaricate dall'editor.", p("Library/Caches/typescript"), icon: "shippingbox.circle"),
            dev("playwright", "Browser Playwright", "Browser scaricati da Playwright: si reinstallano con «npx playwright install».",
                p("Library/Caches/ms-playwright"), icon: "globe"),
            dev("puppeteer", "Browser Puppeteer", "Browser scaricati da Puppeteer.", xdg.appendingPathComponent("puppeteer"), icon: "globe"),
            dev("electron", "Cache Electron", "Binari di Electron scaricati per le build.", p("Library/Caches/electron"), icon: "atom"),
            dev("electronbuilder", "Cache electron-builder", "Strumenti scaricati da electron-builder.",
                p("Library/Caches/electron-builder"), icon: "atom"),
            dev("cargo", "Registro Cargo", "Crate Rust scaricati (sorgenti e archivi), riscaricati alla prossima build.",
                (envURL("CARGO_HOME") ?? p(".cargo")).appendingPathComponent("registry"), icon: "gearshape.2"),
            dev("cargogit", "Dipendenze git di Cargo", "Dipendenze Rust da repository git.",
                (envURL("CARGO_HOME") ?? p(".cargo")).appendingPathComponent("git"), icon: "gearshape.2"),
            dev("gobuild", "Cache build Go", "Risultati di compilazione di Go.",
                envURL("GOCACHE") ?? p("Library/Caches/go-build"), icon: "gearshape.2", command: ["go", "clean", "-cache"]),
            dev("gomod", "Moduli Go", "Moduli scaricati da Go (file in sola lettura: si puliscono con «go clean -modcache»).",
                envURL("GOMODCACHE") ?? p("go/pkg/mod"), icon: "gearshape.2", command: ["go", "clean", "-modcache"]),
            dev("gradle", "Cache Gradle", "Dipendenze e build cache di Gradle.",
                (envURL("GRADLE_USER_HOME") ?? p(".gradle")).appendingPathComponent("caches"), icon: "gearshape.2"),
            dev("gradlewrapper", "Distribuzioni Gradle", "Versioni di Gradle scaricate dai wrapper dei progetti.",
                (envURL("GRADLE_USER_HOME") ?? p(".gradle")).appendingPathComponent("wrapper/dists"), icon: "gearshape.2"),
            dev("maven", "Repository Maven", "Dipendenze Java scaricate da Maven.", p(".m2/repository"), icon: "cup.and.saucer"),
            dev("pub", "Cache pub (Dart/Flutter)", "Pacchetti Dart e Flutter, riscaricati con «flutter pub get».",
                (envURL("PUB_CACHE") ?? p(".pub-cache")).appendingPathComponent("hosted"), icon: "bird"),
            dev("cocoapods", "Cache CocoaPods", "Pod scaricati da CocoaPods.", p("Library/Caches/CocoaPods"), icon: "apple.logo"),
            dev("swiftpm", "Cache Swift Package Manager", "Pacchetti Swift scaricati.", p("Library/Caches/org.swift.swiftpm"), icon: "swift"),
            dev("carthage", "Cache Carthage", "Dipendenze scaricate da Carthage.", p("Library/Caches/org.carthage.CarthageKit"), icon: "apple.logo"),
            dev("nuget", "Pacchetti NuGet", "Pacchetti .NET scaricati.", envURL("NUGET_PACKAGES") ?? p(".nuget/packages"), icon: "number"),
            dev("composer", "Cache Composer", "Pacchetti PHP scaricati da Composer.", p("Library/Caches/composer"), icon: "chevron.left.forwardslash.chevron.right"),
            dev("ccache", "ccache", "Cache di compilazione C/C++.", p("Library/Caches/ccache"), icon: "gearshape.2"),
            dev("homebrew", "Cache Homebrew", "Pacchetti scaricati da Homebrew. «brew cleanup» rimuove anche le versioni vecchie installate.",
                envURL("HOMEBREW_CACHE") ?? p("Library/Caches/Homebrew"), icon: "mug", command: ["brew", "cleanup", "--prune=all"]),
        ]

        // Altre cartelle in ~/.cache non coperte sopra (cache XDG di strumenti da riga di comando).
        let known = Set(list.map { $0.url.standardizedFileURL.path })
        // Hugging Face è gestito per singolo modello nella sezione «Modelli LLM».
        let skip: Set<String> = ["huggingface"]
        let fm = FileManager.default
        let extra = ((try? fm.contentsOfDirectory(at: xdg, includingPropertiesForKeys: [.isDirectoryKey])) ?? [])
            .filter { url in
                (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
                    && !skip.contains(url.lastPathComponent)
                    && !known.contains(url.standardizedFileURL.path)
            }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            .map { url in
                dev("xdg:" + url.lastPathComponent, "~/.cache/\(url.lastPathComponent)",
                    "Cache di uno strumento da riga di comando: viene ricreata quando serve.", url, icon: "folder")
            }
        list += extra
        return list
    }
}

@MainActor
final class CleanupModel: ObservableObject {
    @Published private(set) var categories = CleanupCategory.all()
    /// nil = cartella non presente
    @Published var sizes: [String: Int64?] = [:]
    @Published var loading: Set<String> = []
    @Published var busy: Set<String> = []
    @Published var message: String?

    /// Totale senza contare due volte le cartelle contenute in un'altra categoria (es. pip dentro Library/Caches).
    var totalReclaimable: Int64 {
        let counted = categories.filter { $0.action != .review }
        return counted.filter { c in
            !counted.contains { other in other.id != c.id && c.url.path.hasPrefix(other.url.path + "/") }
        }
        .compactMap { sizes[$0.id] ?? nil }
        .reduce(0, +)
    }

    func refreshAll() {
        categories = CleanupCategory.all()
        categories.forEach(refresh)
    }

    func refresh(_ category: CleanupCategory) {
        loading.insert(category.id)
        let url = category.url
        let id = category.id
        Task.detached(priority: .utility) { [weak self] in
            let size = DiskScanner.directorySize(url)
            await self?.setSize(size, for: id)
        }
    }

    private func setSize(_ size: Int64?, for id: String) {
        sizes[id] = .some(size)
        loading.remove(id)
    }

    func clean(_ category: CleanupCategory, onDone: @escaping @MainActor @Sendable () -> Void) {
        switch category.action {
        case .review:
            NSWorkspace.shared.open(category.url)
        case .emptyTrash:
            emptyTrash()
            refresh(category)
            onDone()
        case .trashContents:
            busy.insert(category.id)
            Task.detached(priority: .userInitiated) { [weak self] in
                let outcome = CleanupModel.performClean(category)
                await self?.finishClean(category, outcome: outcome, onDone: onDone)
            }
        }
    }

    enum CleanOutcome: Sendable {
        case trashed(failures: Int)
        case command(name: String, status: Int32, output: String)
    }

    /// Usa il comando ufficiale dello strumento se installato, altrimenti sposta il contenuto nel Cestino.
    nonisolated static func performClean(_ category: CleanupCategory) -> CleanOutcome {
        if let command = category.command, let tool = command.first {
            let which = Shell.run("/usr/bin/which", [tool], includeStderr: false)
            if which.status == 0 {
                let path = which.output.trimmingCharacters(in: .whitespacesAndNewlines)
                let r = Shell.run(path, Array(command.dropFirst()))
                return .command(name: command.joined(separator: " "), status: r.status, output: r.output)
            }
        }
        return .trashed(failures: trashContents(of: category.url))
    }

    private func finishClean(_ category: CleanupCategory, outcome: CleanOutcome,
                             onDone: @MainActor @Sendable () -> Void) {
        busy.remove(category.id)
        switch outcome {
        case .trashed(let failures):
            message = failures == 0
                ? L("«\(category.title)» spostato nel Cestino. Svuota il Cestino per liberare lo spazio.")
                : L("«\(category.title)»: \(failures) elementi non spostati (probabilmente in uso o protetti).")
        case .command(let name, let status, let output):
            let tail = output.split(separator: "\n").suffix(5).joined(separator: "\n")
            message = status == 0
                ? L("«\(category.title)»: eseguito «\(name)», spazio liberato definitivamente.") + (tail.isEmpty ? "" : "\n\n\(tail)")
                : L("«\(name)» non riuscito:\n\(tail)")
        }
        refresh(category)
        if let trash = categories.first(where: { $0.action == .emptyTrash }) {
            refresh(trash)
        }
        onDone()
    }

    nonisolated private static func trashContents(of url: URL) -> Int {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: []) else {
            return 1
        }
        var failures = 0
        for item in items {
            do { try fm.trashItem(at: item, resultingItemURL: nil) } catch { failures += 1 }
        }
        return failures
    }

    private func emptyTrash() {
        let script = NSAppleScript(source: "tell application \"Finder\" to empty trash")
        var error: NSDictionary?
        script?.executeAndReturnError(&error)
        if let error {
            let msg = error[NSAppleScript.errorMessage] as? String ?? L("errore sconosciuto")
            message = L("Impossibile svuotare il Cestino: \(msg)")
        } else {
            message = L("Cestino svuotato.")
        }
    }
}
