import Foundation

/// Runtime dei simulatori installato (immagine disco di iOS, watchOS, tvOS, visionOS).
struct SimRuntime: Identifiable, Sendable {
    let identifier: String
    let runtimeIdentifier: String
    let version: String
    let build: String
    let platform: String
    let sizeBytes: Int64
    let deletable: Bool
    let lastUsed: Date?
    let state: String
    let imagePath: String?

    var id: String { identifier }

    var title: String { "\(platform) \(version)" }

    /// "com.apple.platform.iphonesimulator" → "iOS"
    static func platformName(_ platformIdentifier: String, runtimeIdentifier: String) -> String {
        let p = platformIdentifier.lowercased()
        if p.contains("iphone") { return "iOS" }
        if p.contains("watch") { return "watchOS" }
        if p.contains("appletv") { return "tvOS" }
        if p.contains("xr") || p.contains("vision") { return "visionOS" }
        // Ripiego: "com.apple.CoreSimulator.SimRuntime.iOS-18-3" → "iOS"
        return runtimeIdentifier.split(separator: ".").last?.split(separator: "-").first.map(String.init) ?? L("Simulatore")
    }
}

struct SimDevice: Identifiable, Sendable {
    let udid: String
    let name: String
    let runtimeIdentifier: String
    let isAvailable: Bool
    let state: String
    let dataSize: Int64
    let availabilityError: String?

    var id: String { udid }
    var isBooted: Bool { state == "Booted" }

    /// "com.apple.CoreSimulator.SimRuntime.iOS-18-3" → "iOS 18.3"
    var runtimeLabel: String {
        let last = runtimeIdentifier.split(separator: ".").last.map(String.init) ?? runtimeIdentifier
        let parts = last.split(separator: "-")
        guard let os = parts.first else { return last }
        return parts.count > 1 ? "\(os) \(parts.dropFirst().joined(separator: "."))" : String(os)
    }
}

enum SimctlParser {
    static func runtimes(from data: Data) -> [SimRuntime] {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        let iso = ISO8601DateFormatter()
        return obj.values.compactMap { value -> SimRuntime? in
            guard let r = value as? [String: Any], let id = r["identifier"] as? String else { return nil }
            let runtimeID = r["runtimeIdentifier"] as? String ?? ""
            return SimRuntime(
                identifier: id, runtimeIdentifier: runtimeID,
                version: r["version"] as? String ?? "?", build: r["build"] as? String ?? "",
                platform: SimRuntime.platformName(r["platformIdentifier"] as? String ?? "", runtimeIdentifier: runtimeID),
                sizeBytes: (r["sizeBytes"] as? NSNumber)?.int64Value ?? 0,
                deletable: r["deletable"] as? Bool ?? false,
                lastUsed: (r["lastUsedAt"] as? String).flatMap(iso.date(from:)),
                state: r["state"] as? String ?? "",
                imagePath: r["path"] as? String)
        }
        .sorted { $0.sizeBytes > $1.sizeBytes }
    }

    static func devices(from data: Data) -> [SimDevice] {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let byRuntime = obj["devices"] as? [String: [[String: Any]]] else { return [] }
        return byRuntime.flatMap { runtime, list in
            list.compactMap { d -> SimDevice? in
                guard let udid = d["udid"] as? String else { return nil }
                return SimDevice(
                    udid: udid, name: d["name"] as? String ?? udid, runtimeIdentifier: runtime,
                    isAvailable: d["isAvailable"] as? Bool ?? true, state: d["state"] as? String ?? "",
                    dataSize: (d["dataPathSize"] as? NSNumber)?.int64Value ?? 0,
                    availabilityError: d["availabilityError"] as? String)
            }
        }
        .sorted { $0.dataSize != $1.dataSize ? $0.dataSize > $1.dataSize : $0.name < $1.name }
    }
}

@MainActor
final class SimulatorsModel: ObservableObject {
    enum Availability { case unknown, available, missing }

    @Published var availability: Availability = .unknown
    @Published var runtimes: [SimRuntime] = []
    @Published var devices: [SimDevice] = []
    @Published var isLoading = false
    @Published var busy = false
    @Published var message: String?
    @Published var lastUpdate: Date?

    var unavailableDevices: [SimDevice] { devices.filter { !$0.isAvailable } }
    var runtimesSize: Int64 { runtimes.reduce(0) { $0 + $1.sizeBytes } }
    var devicesSize: Int64 { devices.reduce(0) { $0 + $1.dataSize } }

    func devices(for runtime: SimRuntime) -> [SimDevice] {
        devices.filter { $0.runtimeIdentifier == runtime.runtimeIdentifier }
    }

    func refresh() {
        isLoading = true
        Task.detached(priority: .userInitiated) { [weak self] in
            let result = Self.load()
            await self?.apply(result)
        }
    }

    private struct LoadResult: Sendable {
        var available = false
        var runtimes: [SimRuntime] = []
        var devices: [SimDevice] = []
    }

    private func apply(_ r: LoadResult) {
        availability = r.available ? .available : .missing
        runtimes = r.runtimes
        devices = r.devices
        isLoading = false
        lastUpdate = Date()
    }

    nonisolated private static func simctl(_ args: [String]) -> (status: Int32, output: String) {
        Shell.run("/usr/bin/xcrun", ["simctl"] + args, includeStderr: false)
    }

    nonisolated private static func load() -> LoadResult {
        var r = LoadResult()
        let devices = simctl(["list", "devices", "-j"])
        guard devices.status == 0 else { return r }
        r.available = true
        r.devices = SimctlParser.devices(from: Data(devices.output.utf8))
        let runtimes = simctl(["runtime", "list", "-j"])
        if runtimes.status == 0 {
            r.runtimes = SimctlParser.runtimes(from: Data(runtimes.output.utf8))
        }
        return r
    }

    // MARK: - Azioni

    func delete(_ runtime: SimRuntime) {
        perform(L("Eliminazione del runtime \(runtime.title)")) {
            Shell.run("/usr/bin/xcrun", ["simctl", "runtime", "delete", runtime.identifier])
        }
    }

    func delete(_ device: SimDevice) {
        perform(L("Eliminazione del simulatore «\(device.name)»")) {
            Shell.run("/usr/bin/xcrun", ["simctl", "delete", device.udid])
        }
    }

    /// Riporta il simulatore allo stato iniziale: rimuove app e dati, mantiene il dispositivo.
    func erase(_ device: SimDevice) {
        perform(L("Inizializzazione di «\(device.name)»")) {
            Shell.run("/usr/bin/xcrun", ["simctl", "erase", device.udid])
        }
    }

    func deleteUnavailable() {
        perform(L("Eliminazione dei simulatori non disponibili")) {
            Shell.run("/usr/bin/xcrun", ["simctl", "delete", "unavailable"])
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
        // simctl scrive avvisi di servizio su stderr: si mostrano solo in caso di errore.
        let output = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
        message = result.status == 0 ? L("\(title): completata.") : L("\(title) non riuscita:\n\(output)")
        refresh()
    }
}
