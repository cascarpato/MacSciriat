import XCTest
@testable import MacSciriat

@MainActor
final class LiveUpdatesTests: XCTestCase {
    private var dir: URL!
    private let fm = FileManager.default

    override func setUp() async throws {
        dir = fm.temporaryDirectory.appendingPathComponent("MacSciriatTests-\(UUID().uuidString)")
            .resolvingSymlinksInPath()
        try fm.createDirectory(at: dir.appendingPathComponent("sub"), withIntermediateDirectories: true)
        try write("keep.bin", mb: 1)
        try write("remove.bin", mb: 2)
        try write("sub/inner.bin", mb: 1)
    }

    override func tearDown() async throws {
        try? fm.removeItem(at: dir)
    }

    private func write(_ name: String, mb: Int) throws {
        // Dati casuali: occupano davvero spazio (niente file sparsi o compressi).
        var bytes = [UInt8](repeating: 0, count: mb * 1024 * 1024)
        for i in stride(from: 0, to: bytes.count, by: 4096) { bytes[i] = UInt8.random(in: 1...255) }
        try Data(bytes).write(to: dir.appendingPathComponent(name))
    }

    private func waitUntil(_ timeout: TimeInterval = 10, _ condition: () -> Bool) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() && Date() < deadline {
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    private func child(_ node: FileNode?, _ name: String) -> FileNode? {
        node?.children.first { $0.name == name }
    }

    func testTreeFollowsFileSystemChanges() async throws {
        let model = AppModel()
        model.scan(dir)
        await waitUntil { model.root != nil }
        let root = try XCTUnwrap(model.root)
        XCTAssertTrue(model.isWatching)
        XCTAssertEqual(root.itemCount, 3)
        let initialSize = root.size

        // 1. Cancellazione esterna (come dal Finder)
        let removedSize = try XCTUnwrap(child(root, "remove.bin")).size
        try fm.removeItem(at: dir.appendingPathComponent("remove.bin"))
        await waitUntil { child(root, "remove.bin") == nil }
        XCTAssertNil(child(root, "remove.bin"), "file cancellato ancora nell'albero")
        XCTAssertEqual(root.size, initialSize - removedSize)
        XCTAssertEqual(root.itemCount, 2)

        // 2. Nuovo file grande (≥ 50 MB) in una sottocartella: deve aggiornare antenati e lista
        try write("sub/big.bin", mb: 55)
        await waitUntil { model.largeFiles.contains { $0.name == "big.bin" } }
        let sub = try XCTUnwrap(child(root, "sub"))
        XCTAssertNotNil(child(sub, "big.bin"))
        XCTAssertEqual(sub.itemCount, 2)
        XCTAssertEqual(root.size, sub.children.reduce(0) { $0 + $1.size } + child(root, "keep.bin")!.size)
        XCTAssertEqual(root.children.first?.name, "sub", "figli non riordinati per dimensione")

        // 3. Nuova cartella annidata creata in un colpo solo
        try fm.createDirectory(at: dir.appendingPathComponent("new/deep"), withIntermediateDirectories: true)
        try write("new/deep/file.bin", mb: 1)
        await waitUntil { child(child(child(root, "new"), "deep"), "file.bin") != nil }
        XCTAssertNotNil(child(child(child(root, "new"), "deep"), "file.bin"))
        XCTAssertEqual(root.itemCount, 4)

        // 4. Cancellazione di un'intera cartella contenente un file grande
        try fm.removeItem(at: dir.appendingPathComponent("sub"))
        await waitUntil { child(root, "sub") == nil }
        XCTAssertNil(child(root, "sub"))
        XCTAssertFalse(model.largeFiles.contains { $0.name == "big.bin" }, "file grande cancellato ancora in lista")
        XCTAssertEqual(root.itemCount, 2)
        XCTAssertEqual(root.size, root.children.reduce(0) { $0 + $1.size })

        model.stopWatching()
    }
}
