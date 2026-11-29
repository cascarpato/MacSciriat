import AppKit
import Foundation

/// Un modello LLM (o un gruppo di file di modelli) trovato sul disco.
struct LLMModel: Identifiable, Sendable {
    enum Source: String, CaseIterable, Sendable {
        case ollama = "Ollama"
        case lmStudio = "LM Studio"
        case huggingFace = "Hugging Face"
        case gpt4all = "GPT4All"
        case jan = "Jan"
        case dockerModels = "Docker Model Runner"
        case caches = "Cache di altri strumenti"
        case other = "Altri file di modelli"

        /// Nome mostrato nell'interfaccia (i nomi dei prodotti restano invariati).
        var title: String {
            switch self {
            case .caches: L("Cache di altri strumenti")
            case .other: L("Altri file di modelli")
            default: rawValue
            }
        }

        var icon: String {
            switch self {
            case .ollama: "brain"
            case .lmStudio: "cpu"
            case .huggingFace: "face.smiling"
            case .gpt4all, .jan: "bubble.left.and.text.bubble.right"
            case .dockerModels: "shippingbox"
            case .caches: "archivebox"
            case .other: "doc.questionmark"
            }
        }
    }

    enum Removal: Sendable {
        /// `ollama rm <nome>`: elimina il manifest e i blob non condivisi.
        case ollama(name: String)
        /// Sposta file o cartella nel Cestino.
        case trash(URL)
        /// Blob di Ollama non referenziati da nessun modello.
        case orphanBlobs([URL])
        /// Solo consultazione.
        case none
    }

    let id: String
    let source: Source
    let name: String
    let detail: String
    /// Dimensione totale del modello.
    let size: Int64
    /// Spazio effettivamente liberato eliminandolo (esclude i dati condivisi con altri modelli).
    let reclaimable: Int64
    let modified: Date?
    let location: URL
    let removal: Removal

    var canRemove: Bool {
        if case .none = removal { return false }
        return true
    }

    var isPermanentRemoval: Bool {
        if case .ollama = removal { return true }
        return false
    }
}

enum LLMScanner {
    private static let home = FileManager.default.homeDirectoryForCurrentUser
    private static let fm = FileManager.default

    static let modelExtensions: Set<String> = ["gguf", "ggml", "safetensors", "ckpt", "pth", "onnx", "mlmodel", "llamafile"]

    /// Cartelle già analizzate in modo specifico: i file al loro interno non vanno ricontati in "Altri".
    static var knownRoots: [URL] {
        ollamaRoots + lmStudioRoots + [huggingFaceHub] + gpt4allRoots + janRoots + [dockerModelsRoot]
            + cacheRoots.map(\.url)
    }

    static func scanAll(extraFiles: [(url: URL, size: Int64)]) -> [LLMModel] {
        var result: [LLMModel] = []
        result += scanOllama()
        result += lmStudioRoots.flatMap { scanTwoLevelFolders($0, source: .lmStudio) }
        result += scanHuggingFace()
        result += gpt4allRoots.flatMap { scanModelFiles(in: $0, source: .gpt4all) }
        result += janRoots.flatMap { scanSubfolders($0, source: .jan) }
        result += scanDockerModels()
        result += scanCaches()

        // File di modelli trovati dalla scansione del disco, fuori dalle cartelle note.
        let roots = knownRoots.map { $0.standardizedFileURL.path + "/" }
        for file in extraFiles where !roots.contains(where: { file.url.standardizedFileURL.path.hasPrefix($0) }) {
            result.append(LLMModel(
                id: "other:" + file.url.path, source: .other, name: file.url.lastPathComponent,
                detail: file.url.deletingLastPathComponent().path.replacingOccurrences(of: home.path, with: "~"),
                size: file.size, reclaimable: file.size, modified: modificationDate(file.url),
                location: file.url, removal: .trash(file.url)))
        }
        return result
    }

    // MARK: - Ollama

    static var ollamaRoots: [URL] {
        var roots: [URL] = []
        if let custom = ProcessInfo.processInfo.environment["OLLAMA_MODELS"], !custom.isEmpty {
            roots.append(URL(fileURLWithPath: custom, isDirectory: true))
        }
        roots.append(home.appendingPathComponent(".ollama/models", isDirectory: true))
        return roots.filter { fm.fileExists(atPath: $0.path) }
    }

    private struct OllamaManifest: Decodable {
        struct Layer: Decodable {
            let mediaType: String?
            let digest: String
            let size: Int64
        }
        let config: Layer?
        let layers: [Layer]?
    }

    private struct OllamaConfig: Decodable {
        let model_format: String?
        let model_family: String?
        let model_type: String?
        let file_type: String?
    }

    static func scanOllama() -> [LLMModel] {
        ollamaRoots.flatMap(scanOllama(root:))
    }

    /// Legge i manifest direttamente dal disco: funziona anche se il server di Ollama è spento.
    static func scanOllama(root: URL) -> [LLMModel] {
        let manifestsDir = root.appendingPathComponent("manifests", isDirectory: true)
        let blobsDir = root.appendingPathComponent("blobs", isDirectory: true)
        guard let enumerator = fm.enumerator(at: manifestsDir, includingPropertiesForKeys: [.isRegularFileKey]) else {
            return []
        }

        var manifests: [(name: String, url: URL, manifest: OllamaManifest)] = []
        while let url = enumerator.nextObject() as? URL {
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true,
                  let data = try? Data(contentsOf: url),
                  let manifest = try? JSONDecoder().decode(OllamaManifest.self, from: data) else { continue }
            // Struttura fissa manifests/registro/namespace/modello/tag: le ultime 4 parti bastano
            // e non dipendono da link simbolici nel percorso (es. /var → /private/var).
            let components = Array(url.pathComponents.suffix(4))
            manifests.append((ollamaName(components), url, manifest))
        }

        // Quanti modelli usano ciascun blob: quelli condivisi non si liberano eliminando un solo modello.
        var refCount: [String: Int] = [:]
        for m in manifests {
            for digest in Set(layers(of: m.manifest).map(\.digest)) { refCount[digest, default: 0] += 1 }
        }

        var result: [LLMModel] = manifests.map { m in
            let all = layers(of: m.manifest)
            let size = all.reduce(0) { $0 + $1.size }
            let unique = all.filter { refCount[$0.digest] == 1 }.reduce(0) { $0 + $1.size }
            return LLMModel(
                id: "ollama:" + m.url.path, source: .ollama, name: m.name,
                detail: ollamaDetail(m.manifest, blobsDir: blobsDir),
                size: size, reclaimable: unique, modified: modificationDate(m.url),
                location: m.url, removal: .ollama(name: m.name))
        }

        // Blob orfani: download interrotti o resti di modelli eliminati male.
        let blobs = (try? fm.contentsOfDirectory(at: blobsDir, includingPropertiesForKeys: nil)) ?? []
        let orphans = blobs.filter { blob in
            let digest = blob.lastPathComponent.replacingOccurrences(of: "sha256-", with: "sha256:")
            return refCount[digest] == nil
        }
        let orphanSize = orphans.reduce(Int64(0)) { $0 + allocatedSize($1) }
        if orphanSize > 0 {
            result.append(LLMModel(
                id: "ollama-orphans:" + root.path, source: .ollama, name: L("Dati orfani"),
                detail: L("\(orphans.count) blob non usati da nessun modello (download interrotti o modelli rimossi)"),
                size: orphanSize, reclaimable: orphanSize, modified: nil,
                location: blobsDir, removal: .orphanBlobs(orphans)))
        }
        return result
    }

    private static func layers(of manifest: OllamaManifest) -> [OllamaManifest.Layer] {
        (manifest.config.map { [$0] } ?? []) + (manifest.layers ?? [])
    }

    /// registry/namespace/model/tag → nome come lo mostra `ollama list`.
    private static func ollamaName(_ c: [String]) -> String {
        guard c.count >= 4 else { return c.joined(separator: "/") }
        let tag = c[c.count - 1]
        let model = c[c.count - 2]
        let namespace = c[c.count - 3]
        let registry = c[0..<(c.count - 3)].joined(separator: "/")
        if registry == "registry.ollama.ai" {
            return namespace == "library" ? "\(model):\(tag)" : "\(namespace)/\(model):\(tag)"
        }
        return "\(registry)/\(namespace)/\(model):\(tag)"
    }

    private static func ollamaDetail(_ manifest: OllamaManifest, blobsDir: URL) -> String {
        var parts: [String] = []
        if let digest = manifest.config?.digest {
            let url = blobsDir.appendingPathComponent(digest.replacingOccurrences(of: ":", with: "-"))
            if let data = try? Data(contentsOf: url),
               let config = try? JSONDecoder().decode(OllamaConfig.self, from: data) {
                parts += [config.model_family, config.model_type, config.file_type, config.model_format]
                    .compactMap { $0?.isEmpty == false ? $0 : nil }
            }
        }
        return parts.isEmpty ? L("modello Ollama") : parts.joined(separator: " · ")
    }

    // MARK: - Altri strumenti

    static var lmStudioRoots: [URL] {
        [".lmstudio/models", ".cache/lm-studio/models"].map { home.appendingPathComponent($0, isDirectory: true) }
    }

    static var huggingFaceHub: URL {
        if let hub = ProcessInfo.processInfo.environment["HF_HUB_CACHE"], !hub.isEmpty {
            return URL(fileURLWithPath: hub, isDirectory: true)
        }
        if let hf = ProcessInfo.processInfo.environment["HF_HOME"], !hf.isEmpty {
            return URL(fileURLWithPath: hf, isDirectory: true).appendingPathComponent("hub", isDirectory: true)
        }
        return home.appendingPathComponent(".cache/huggingface/hub", isDirectory: true)
    }

    static var gpt4allRoots: [URL] {
        ["Library/Application Support/nomic.ai/GPT4All", ".cache/gpt4all"]
            .map { home.appendingPathComponent($0, isDirectory: true) }
    }

    static var janRoots: [URL] {
        ["jan/models", "Library/Application Support/Jan/data/models"]
            .map { home.appendingPathComponent($0, isDirectory: true) }
    }

    static var dockerModelsRoot: URL { home.appendingPathComponent(".docker/models", isDirectory: true) }

    static var cacheRoots: [(name: String, url: URL)] {
        [
            ("Whisper (OpenAI)", ".cache/whisper"),
            ("llama.cpp", "Library/Caches/llama.cpp"),
            ("llama.cpp", ".cache/llama.cpp"),
            ("PyTorch Hub", ".cache/torch/hub"),
            ("MLX", ".cache/mlx"),
            ("Kokoro TTS", ".cache/kokoro"),
        ].map { ($0.0, home.appendingPathComponent($0.1, isDirectory: true)) }
    }

    /// Hugging Face: ogni `models--org--nome` è un modello (i file in snapshots/ sono link ai blob).
    static func scanHuggingFace() -> [LLMModel] {
        let hub = huggingFaceHub
        let items = (try? fm.contentsOfDirectory(at: hub, includingPropertiesForKeys: nil)) ?? []
        return items.compactMap { dir in
            let raw = dir.lastPathComponent
            let kind: String
            if raw.hasPrefix("models--") { kind = L("modello") }
            else if raw.hasPrefix("datasets--") { kind = "dataset" }
            else if raw.hasPrefix("spaces--") { kind = "space" }
            else { return nil }
            guard let size = DiskScanner.directorySize(dir), size > 0 else { return nil }
            let name = raw.split(separator: "-", maxSplits: 2, omittingEmptySubsequences: false)
                .last.map { String($0).replacingOccurrences(of: "--", with: "/") } ?? raw
            return LLMModel(id: "hf:" + dir.path, source: .huggingFace,
                            name: name.hasPrefix("-") ? String(name.dropFirst()) : name,
                            detail: kind, size: size, reclaimable: size, modified: modificationDate(dir),
                            location: dir, removal: .trash(dir))
        }
    }

    /// Struttura editore/modello (LM Studio).
    static func scanTwoLevelFolders(_ root: URL, source: LLMModel.Source) -> [LLMModel] {
        let publishers = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        return publishers.flatMap { publisher -> [LLMModel] in
            let models = (try? fm.contentsOfDirectory(at: publisher, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
            return models.compactMap { dir in
                folderModel(dir, source: source, name: "\(publisher.lastPathComponent)/\(dir.lastPathComponent)")
            }
        }
    }

    static func scanSubfolders(_ root: URL, source: LLMModel.Source) -> [LLMModel] {
        let items = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        return items.compactMap { folderModel($0, source: source, name: $0.lastPathComponent) }
    }

    static func scanModelFiles(in root: URL, source: LLMModel.Source) -> [LLMModel] {
        let items = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        return items.compactMap { file in
            guard modelExtensions.contains(file.pathExtension.lowercased()) || file.pathExtension == "bin" else { return nil }
            let size = allocatedSize(file)
            guard size > 0 else { return nil }
            return LLMModel(id: "\(source.rawValue):" + file.path, source: source, name: file.lastPathComponent,
                            detail: file.pathExtension.uppercased(), size: size, reclaimable: size,
                            modified: modificationDate(file), location: file, removal: .trash(file))
        }
    }

    /// Docker Model Runner: va gestito con `docker model rm`, qui mostriamo solo l'ingombro.
    static func scanDockerModels() -> [LLMModel] {
        guard let size = DiskScanner.directorySize(dockerModelsRoot), size > 1_000_000 else { return [] }
        return [LLMModel(id: "docker-models", source: .dockerModels, name: L("Modelli Docker Model Runner"),
                         detail: L("Gestiscili con «docker model ls» e «docker model rm»"),
                         size: size, reclaimable: size, modified: modificationDate(dockerModelsRoot),
                         location: dockerModelsRoot, removal: .none)]
    }

    static func scanCaches() -> [LLMModel] {
        cacheRoots.compactMap { entry in
            guard let size = DiskScanner.directorySize(entry.url), size > 1_000_000 else { return nil }
            return LLMModel(id: "cache:" + entry.url.path, source: .caches, name: entry.name,
                            detail: entry.url.path.replacingOccurrences(of: home.path, with: "~"),
                            size: size, reclaimable: size, modified: modificationDate(entry.url),
                            location: entry.url, removal: .trash(entry.url))
        }
    }

    private static func folderModel(_ dir: URL, source: LLMModel.Source, name: String) -> LLMModel? {
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: dir.path, isDirectory: &isDir), isDir.boolValue,
              let size = DiskScanner.directorySize(dir), size > 0 else { return nil }
        return LLMModel(id: "\(source.rawValue):" + dir.path, source: source, name: name,
                        detail: dir.path.replacingOccurrences(of: home.path, with: "~"),
                        size: size, reclaimable: size, modified: modificationDate(dir),
                        location: dir, removal: .trash(dir))
    }

    // MARK: - Helpers

    private static func allocatedSize(_ url: URL) -> Int64 {
        let v = try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey])
        return Int64(v?.totalFileAllocatedSize ?? v?.fileAllocatedSize ?? 0)
    }

    private static func modificationDate(_ url: URL) -> Date? {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }

    static var ollamaPath: String? {
        ["/usr/local/bin/ollama", "/opt/homebrew/bin/ollama", "/Applications/Ollama.app/Contents/Resources/ollama"]
            .first { fm.isExecutableFile(atPath: $0) }
    }
}

@MainActor
final class LLMModelsModel: ObservableObject {
    @Published var models: [LLMModel] = []
    @Published var isLoading = false
    @Published var removing: Set<String> = []
    @Published var message: String?
    @Published var lastUpdate: Date?

    var totalSize: Int64 { models.reduce(0) { $0 + $1.size } }

    func refresh(extraFiles: [(url: URL, size: Int64)]) {
        isLoading = true
        Task.detached(priority: .userInitiated) { [weak self] in
            let found = LLMScanner.scanAll(extraFiles: extraFiles)
            await self?.apply(found)
        }
    }

    private func apply(_ found: [LLMModel]) {
        models = found.sorted { $0.size > $1.size }
        isLoading = false
        lastUpdate = Date()
    }

    func remove(_ model: LLMModel, onDone: @escaping @MainActor @Sendable () -> Void) {
        removing.insert(model.id)
        let removal = model.removal
        let name = model.name
        Task.detached(priority: .userInitiated) { [weak self] in
            let error = Self.perform(removal)
            await self?.finishRemoval(id: model.id, name: name, freed: model.reclaimable, error: error, onDone: onDone)
        }
    }

    private func finishRemoval(id: String, name: String, freed: Int64, error: String?,
                               onDone: @MainActor @Sendable () -> Void) {
        removing.remove(id)
        if let error {
            message = L("Impossibile eliminare «\(name)»:\n\(error)")
        } else {
            models.removeAll { $0.id == id }
            message = L("«\(name)» eliminato · \(formatBytes(freed)) recuperati.")
        }
        onDone()
    }

    /// Restituisce un messaggio d'errore, oppure nil se è andato tutto bene.
    nonisolated private static func perform(_ removal: LLMModel.Removal) -> String? {
        let fm = FileManager.default
        switch removal {
        case .none:
            return L("Questo elemento va gestito dallo strumento che lo ha scaricato.")
        case .trash(let url):
            do { try fm.trashItem(at: url, resultingItemURL: nil); return nil }
            catch { return error.localizedDescription }
        case .orphanBlobs(let urls):
            let failed = urls.filter { (try? fm.trashItem(at: $0, resultingItemURL: nil)) == nil }
            return failed.isEmpty ? nil : L("\(failed.count) blob non spostati nel Cestino.")
        case .ollama(let name):
            guard let ollama = LLMScanner.ollamaPath else { return L("Comando ollama non trovato.") }
            let result = DockerModel.run(ollama, ["rm", name])
            if result.status == 0 { return nil }
            let output = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
            if output.localizedCaseInsensitiveContains("connect") {
                return L("Il server di Ollama non è in esecuzione: apri l'app Ollama e riprova.\n\(output)")
            }
            return output
        }
    }
}
