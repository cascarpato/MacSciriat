import XCTest
@testable import MacSciriat

final class LLMScannerTests: XCTestCase {
    private let fm = FileManager.default

    /// Archivio Ollama finto: due modelli che condividono un blob, più un blob orfano.
    func testOllamaSharedAndOrphanBlobs() throws {
        let root = fm.temporaryDirectory.appendingPathComponent("ollama-test-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: root) }
        let blobs = root.appendingPathComponent("blobs")
        try fm.createDirectory(at: blobs, withIntermediateDirectories: true)

        func blob(_ hex: String, bytes: Int) throws {
            try Data((0..<bytes).map { _ in UInt8.random(in: 0...255) })
                .write(to: blobs.appendingPathComponent("sha256-\(hex)"))
        }
        func manifest(_ path: String, layers: [(String, Int)], config: String) throws {
            let url = root.appendingPathComponent("manifests/\(path)")
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let json: [String: Any] = [
                "config": ["digest": "sha256:\(config)", "size": 50],
                "layers": layers.map { ["mediaType": "application/vnd.ollama.image.model",
                                        "digest": "sha256:\($0.0)", "size": $0.1] },
            ]
            try JSONSerialization.data(withJSONObject: json).write(to: url)
        }

        try blob("cfg1", bytes: 50)
        try Data(#"{"model_family":"llama","model_type":"8B","file_type":"Q4_K_M","model_format":"gguf"}"#.utf8)
            .write(to: blobs.appendingPathComponent("sha256-cfg1"))
        try blob("shared", bytes: 1000)
        try blob("onlyA", bytes: 3000)
        try blob("onlyB", bytes: 2000)
        try blob("orphan", bytes: 100_000)

        try manifest("registry.ollama.ai/library/alpha/latest", layers: [("shared", 1000), ("onlyA", 3000)], config: "cfg1")
        try manifest("registry.ollama.ai/someone/beta/7b", layers: [("shared", 1000), ("onlyB", 2000)], config: "cfg1")

        let models = LLMScanner.scanOllama(root: root)
        let byName = Dictionary(uniqueKeysWithValues: models.map { ($0.name, $0) })

        let alpha = try XCTUnwrap(byName["alpha:latest"])
        XCTAssertEqual(alpha.size, 50 + 1000 + 3000)
        XCTAssertEqual(alpha.reclaimable, 3000, "il blob condiviso non si libera eliminando un solo modello")
        XCTAssertEqual(alpha.detail, "llama · 8B · Q4_K_M · gguf")

        let beta = try XCTUnwrap(byName["someone/beta:7b"])
        XCTAssertEqual(beta.reclaimable, 2000)

        let orphans = try XCTUnwrap(byName["Dati orfani"])
        XCTAssertGreaterThanOrEqual(orphans.size, 100_000)
        guard case .orphanBlobs(let urls) = orphans.removal else { return XCTFail("rimozione errata") }
        XCTAssertEqual(urls.map(\.lastPathComponent), ["sha256-orphan"])
    }

    /// Sola lettura sui modelli reali: i nomi devono coincidere con quelli di `ollama list`.
    func testRealOllamaMatchesCLI() throws {
        let models = LLMScanner.scanOllama().filter { if case .ollama = $0.removal { true } else { false } }
        try XCTSkipIf(models.isEmpty, "Ollama non presente")
        let ollama = try XCTUnwrap(LLMScanner.ollamaPath)
        let output = DockerModel.run(ollama, ["list"]).output
        try XCTSkipIf(!output.contains("NAME"), "server Ollama non attivo")
        let cliNames = Set(output.split(separator: "\n").dropFirst().compactMap { $0.split(separator: " ").first.map(String.init) })
        XCTAssertEqual(Set(models.map(\.name)), cliNames)
        for m in models.sorted(by: { $0.size > $1.size }) {
            print("  \(m.name.padding(toLength: 22, withPad: " ", startingAt: 0)) \(formatBytes(m.size).padding(toLength: 9, withPad: " ", startingAt: 0)) liberabili \(formatBytes(m.reclaimable))  [\(m.detail)]")
        }
    }
}
