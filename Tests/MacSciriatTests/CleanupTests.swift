import XCTest
@testable import MacSciriat

final class CleanupTests: XCTestCase {
    func testDeveloperCachesIncludeUVAndXDGFolders() {
        let dev = CleanupCategory.developer()
        let uv = dev.first { $0.id == "uv" }
        XCTAssertNotNil(uv)
        if ProcessInfo.processInfo.environment["UV_CACHE_DIR"] == nil {
            XCTAssertEqual(uv?.url.path, CleanupCategory.xdgCache.appendingPathComponent("uv").path)
        }
        XCTAssertEqual(Set(dev.map(\.id)).count, dev.count, "id duplicati")
        XCTAssertFalse(dev.contains { $0.id == "xdg:huggingface" }, "Hugging Face è gestito in Modelli LLM")
        XCTAssertFalse(dev.contains { $0.id == "xdg:uv" }, "uv non va elencato due volte")
    }

    func testFallbackToTrashWhenToolMissing() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("cleanup-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try Data(repeating: 1, count: 1000).write(to: dir.appendingPathComponent("a.bin"))

        let c = CleanupCategory(id: "t", title: "Test", detail: "", icon: "", url: dir,
                                action: .trashContents, group: .developer,
                                command: ["strumento-che-non-esiste-123", "clean"])
        guard case .trashed(let failures) = CleanupModel.performClean(c) else {
            return XCTFail("doveva ripiegare sul Cestino")
        }
        XCTAssertEqual(failures, 0)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path), [])
    }

    @MainActor
    func testTotalDoesNotDoubleCountNestedCaches() async throws {
        let model = CleanupModel()
        model.refreshAll()
        let deadline = Date().addingTimeInterval(120)
        while !model.loading.isEmpty && Date() < deadline { try await Task.sleep(for: .milliseconds(200)) }
        let naive = model.categories.filter { $0.action != .review }.compactMap { model.sizes[$0.id] ?? nil }.reduce(0, +)
        XCTAssertLessThanOrEqual(model.totalReclaimable, naive)
        let found = model.categories.filter { $0.group == .developer }
            .compactMap { c in (model.sizes[c.id] ?? nil).flatMap { $0 > 0 ? "\(c.title) \(formatBytes($0))" : nil } }
        print("cache sviluppo:", found, "totale:", formatBytes(model.totalReclaimable))
    }
}
