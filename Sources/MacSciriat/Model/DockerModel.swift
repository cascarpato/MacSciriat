import AppKit
import Foundation

/// Una riga di `docker system df`.
struct DockerUsage: Identifiable, Decodable {
    let type: String
    let totalCount: String
    let active: String
    let size: String
    let reclaimable: String
    var id: String { type }

    enum CodingKeys: String, CodingKey {
        case type = "Type", totalCount = "TotalCount", active = "Active", size = "Size", reclaimable = "Reclaimable"
    }
}

struct DockerContainer: Identifiable, Decodable {
    let id: String
    let names: String
    let image: String
    let status: String
    let size: String?
    let createdSince: String?

    enum CodingKeys: String, CodingKey {
        case id = "ID", names = "Names", image = "Image", status = "Status", size = "Size", createdSince = "RunningFor"
    }
}

struct DockerImage: Identifiable, Decodable {
    let imageID: String
    let repository: String
    let tag: String
    let size: String
    /// Spazio occupato solo da questa immagine (layer non condivisi): è quanto si libera eliminandola.
    let uniqueSize: String?
    let containersRaw: String?
    let createdSince: String
    /// Nomi dei container che usano l'immagine (calcolato, non decodificato).
    var usedBy: [String] = []

    enum CodingKeys: String, CodingKey {
        case imageID = "ID", repository = "Repository", tag = "Tag", size = "Size",
             uniqueSize = "UniqueSize", containersRaw = "Containers", createdSince = "CreatedSince"
    }

    /// Lo stesso ID può comparire con più tag.
    var id: String { imageID + "|" + displayName }
    var shortID: String { String(imageID.replacingOccurrences(of: "sha256:", with: "").prefix(12)) }
    var isDangling: Bool { repository == "<none>" }
    var displayName: String { isDangling ? "<none>" : "\(repository):\(tag)" }
    var containerCount: Int { max(Int(containersRaw ?? "") ?? 0, usedBy.count) }
    var isInUse: Bool { containerCount > 0 }
    var sizeBytes: Int64 { DockerSize.parse(size) ?? 0 }
    var reclaimableBytes: Int64 { DockerSize.parse(uniqueSize) ?? sizeBytes }
    /// Riferimento per `docker rmi`: per nome se ha un tag (l'ID fallirebbe se l'immagine ha più tag).
    var removalReference: String { isDangling || tag == "<none>" ? shortID : displayName }

    func isUsed(by container: DockerContainer) -> Bool {
        let ref = container.image
        if ref == displayName || (tag == "latest" && ref == repository) { return true }
        let bareRef = ref.replacingOccurrences(of: "sha256:", with: "")
        let bareID = imageID.replacingOccurrences(of: "sha256:", with: "")
        return bareRef.count >= 12 && bareID.hasPrefix(bareRef)
    }
}

/// Converte le dimensioni testuali di Docker ("2.46GB", "65.1MB (virtual 1.44GB)") in byte.
enum DockerSize {
    static func parse(_ text: String?) -> Int64? {
        guard let text = text?.trimmingCharacters(in: .whitespaces), !text.isEmpty, text != "N/A" else { return nil }
        let token = String(text.split(separator: " ").first ?? Substring(text))
        let unitStart = token.firstIndex(where: \.isLetter) ?? token.endIndex
        guard let value = Double(token[..<unitStart]) else { return nil }
        let multiplier: Double
        switch token[unitStart...].uppercased() {
        case "", "B": multiplier = 1
        case "KB": multiplier = 1e3
        case "MB": multiplier = 1e6
        case "GB": multiplier = 1e9
        case "TB": multiplier = 1e12
        default: return nil
        }
        return Int64(value * multiplier)
    }
}

enum DockerPrune: String, Identifiable, CaseIterable {
    case containers, danglingImages, allUnusedImages, buildCache, volumes, everything

    var id: String { rawValue }

    var title: String {
        switch self {
        case .containers: L("Container fermi")
        case .danglingImages: L("Immagini orfane (<none>)")
        case .allUnusedImages: L("Tutte le immagini non usate")
        case .buildCache: L("Cache di build")
        case .volumes: L("Volumi non usati")
        case .everything: L("Pulizia completa")
        }
    }

    var arguments: [String] {
        switch self {
        case .containers: ["container", "prune", "-f"]
        case .danglingImages: ["image", "prune", "-f"]
        case .allUnusedImages: ["image", "prune", "-a", "-f"]
        case .buildCache: ["builder", "prune", "-a", "-f"]
        case .volumes: ["volume", "prune", "-a", "-f"]
        case .everything: ["system", "prune", "-a", "-f"]
        }
    }

    var warning: String {
        switch self {
        case .containers:
            L("Verranno eliminati tutti i container fermi, inclusi i dati scritti al loro interno.")
        case .danglingImages:
            L("Verranno eliminate le immagini senza tag non usate da alcun container. Operazione sicura.")
        case .allUnusedImages:
            L("Verranno eliminate tutte le immagini non usate da un container: dovrai riscaricarle o ricompilarle.")
        case .buildCache:
            L("Verrà eliminata tutta la cache di build: le prossime build saranno più lente.")
        case .volumes:
            L("ATTENZIONE: verranno eliminati tutti i volumi non collegati a un container, compresi i dati dei database. Operazione irreversibile.")
        case .everything:
            L("Elimina container fermi, reti inutilizzate, immagini non usate e cache di build. I volumi NON vengono toccati.")
        }
    }

    var isDangerous: Bool { self == .volumes || self == .allUnusedImages || self == .everything }
}

@MainActor
final class DockerModel: ObservableObject {
    enum State: Equatable {
        case unknown, notInstalled, daemonStopped, running(String)
    }

    @Published var state: State = .unknown
    @Published var usage: [DockerUsage] = []
    @Published var stoppedContainers: [DockerContainer] = []
    @Published var images: [DockerImage] = []
    @Published var isRemovingImages = false
    @Published var isLoading = false
    @Published var runningPrune: DockerPrune?
    @Published var message: String?
    @Published var diskImageSize: Int64?

    nonisolated static let dockerPath: String? = {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidates = [
            "/usr/local/bin/docker",
            "/opt/homebrew/bin/docker",
            "/Applications/Docker.app/Contents/Resources/bin/docker",
            "\(home)/.orbstack/bin/docker",
            "\(home)/.docker/bin/docker",
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }()

    /// Disco virtuale di Docker Desktop: è qui che finisce davvero lo spazio.
    nonisolated static let diskImageURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw")

    func refresh() {
        guard let docker = Self.dockerPath else {
            state = .notInstalled
            return
        }
        isLoading = true
        Task.detached(priority: .userInitiated) { [weak self] in
            let result = await Self.load(docker: docker)
            await self?.apply(result)
        }
    }

    private struct LoadResult: Sendable {
        var state: State
        var usage: [DockerUsage] = []
        var containers: [DockerContainer] = []
        var images: [DockerImage] = []
        var diskImageSize: Int64?
    }

    private nonisolated static func load(docker: String) async -> LoadResult {
        let diskSize = (try? diskImageURL.resourceValues(forKeys: [.totalFileAllocatedSizeKey]))?
            .totalFileAllocatedSize.map(Int64.init)

        let version = run(docker, ["version", "--format", "{{.Server.Version}}"])
        guard version.status == 0 else {
            return LoadResult(state: .daemonStopped, diskImageSize: diskSize)
        }
        var r = LoadResult(state: .running(version.output.trimmingCharacters(in: .whitespacesAndNewlines)),
                           diskImageSize: diskSize)
        r.usage = decodeLines(run(docker, ["system", "df", "--format", "{{json .}}"]).output)
        r.containers = decodeLines(run(docker, [
            "ps", "-a", "-s", "--filter", "status=exited", "--filter", "status=created",
            "--filter", "status=dead", "--format", "{{json .}}",
        ]).output)
        r.images = loadImages(docker: docker)
        return r
    }

    private func apply(_ r: LoadResult) {
        state = r.state
        usage = r.usage
        stoppedContainers = r.containers
        images = r.images
        diskImageSize = r.diskImageSize
        isLoading = false
    }

    func prune(_ kind: DockerPrune, onDone: @escaping @MainActor @Sendable () -> Void) {
        guard let docker = Self.dockerPath else { return }
        runningPrune = kind
        Task.detached(priority: .userInitiated) { [weak self] in
            let result = Self.run(docker, kind.arguments)
            await self?.finishPrune(kind, result: result, onDone: onDone)
        }
    }

    private func finishPrune(_ kind: DockerPrune, result: (status: Int32, output: String),
                             onDone: @MainActor @Sendable () -> Void) {
        runningPrune = nil
        if result.status == 0 {
            let reclaimed = result.output
                .split(separator: "\n")
                .last { $0.localizedCaseInsensitiveContains("reclaimed") }
                .map { String($0).replacingOccurrences(of: "Total reclaimed space:", with: "").trimmingCharacters(in: .whitespaces) }
            message = L("«\(kind.title)» completato. Spazio recuperato: \(reclaimed ?? "0B").")
        } else {
            message = L("Errore durante «\(kind.title)»:\n\(result.output)")
        }
        refresh()
        onDone()
    }

    /// Tutte le immagini con dimensione reale e container che le usano.
    private nonisolated static func loadImages(docker: String) -> [DockerImage] {
        // `system df -v` fornisce UniqueSize e il numero di container; `docker images` è il ripiego.
        let verbose = run(docker, ["system", "df", "-v", "--format", "{{json .Images}}"]).output
        var images = (try? JSONDecoder().decode([DockerImage].self, from: Data(verbose.utf8))) ?? []
        if images.isEmpty {
            images = decodeLines(run(docker, ["images", "--format", "{{json .}}"]).output)
        }
        let containers: [DockerContainer] = decodeLines(run(docker, ["ps", "-a", "--format", "{{json .}}"]).output)
        for i in images.indices {
            images[i].usedBy = containers.filter { images[i].isUsed(by: $0) }.map(\.names)
        }
        return images.sorted { $0.reclaimableBytes > $1.reclaimableBytes }
    }

    /// Elimina le immagini indicate con `docker rmi` (senza -f: Docker rifiuta quelle in uso).
    func remove(_ toRemove: [DockerImage], onDone: @escaping @MainActor @Sendable () -> Void) {
        guard let docker = Self.dockerPath, !toRemove.isEmpty else { return }
        isRemovingImages = true
        let items = toRemove.map { (ref: $0.removalReference, bytes: $0.reclaimableBytes) }
        Task.detached(priority: .userInitiated) { [weak self] in
            var freed: Int64 = 0
            var removed = 0
            var failures: [String] = []
            for item in items {
                let result = Self.run(docker, ["rmi", item.ref])
                if result.status == 0 {
                    removed += 1
                    freed += item.bytes
                } else {
                    failures.append("• \(item.ref): \(result.output.trimmingCharacters(in: .whitespacesAndNewlines))")
                }
            }
            await self?.finishRemoval(removed: removed, freed: freed, failures: failures, onDone: onDone)
        }
    }

    private func finishRemoval(removed: Int, freed: Int64, failures: [String],
                               onDone: @MainActor @Sendable () -> Void) {
        isRemovingImages = false
        var text = L("Immagini eliminate: \(removed) · circa \(formatBytes(freed)) liberati.")
        if !failures.isEmpty {
            text += L("\n\nNon eliminate:\n") + failures.joined(separator: "\n")
        }
        message = text
        refresh()
        onDone()
    }

    func startDockerDesktop() {
        let url = URL(fileURLWithPath: "/Applications/Docker.app")
        NSWorkspace.shared.openApplication(at: url, configuration: .init()) { [weak self] _, error in
            guard let error else { return }
            let text = L("Impossibile avviare Docker Desktop: \(error.localizedDescription)")
            Task { @MainActor in self?.message = text }
        }
        // Il demone impiega qualche secondo: ricontrolla periodicamente.
        Task { [weak self] in
            for _ in 0..<20 {
                try? await Task.sleep(for: .seconds(3))
                guard let self else { return }
                self.refresh()
                if case .running = self.state { return }
            }
        }
    }

    // MARK: - Helpers

    private nonisolated static func decodeLines<T: Decodable>(_ output: String) -> [T] {
        let decoder = JSONDecoder()
        return output.split(separator: "\n").compactMap {
            try? decoder.decode(T.self, from: Data($0.utf8))
        }
    }

    @discardableResult
    nonisolated static func run(_ executable: String, _ args: [String]) -> (status: Int32, output: String) {
        Shell.run(executable, args)
    }
}
