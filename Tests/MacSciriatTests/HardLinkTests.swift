import XCTest
@testable import MacSciriat

final class HardLinkTests: XCTestCase {
    private var root: URL!
    private let fm = FileManager.default

    override func setUpWithError() throws {
        root = fm.temporaryDirectory.appendingPathComponent("hardlinks-\(UUID().uuidString)")
        for d in ["a", "b", "c"] {
            try fm.createDirectory(at: root.appendingPathComponent(d), withIntermediateDirectories: true)
        }
        // Un file da 2 MB presente in tre cartelle tramite collegamenti fisici.
        try Data(repeating: 9, count: 2_000_000).write(to: root.appendingPathComponent("a/big.bin"))
        try fm.linkItem(at: root.appendingPathComponent("a/big.bin"), to: root.appendingPathComponent("b/big.bin"))
        try fm.linkItem(at: root.appendingPathComponent("a/big.bin"), to: root.appendingPathComponent("c/big.bin"))
        // File normale come riferimento.
        try Data(repeating: 1, count: 500_000).write(to: root.appendingPathComponent("c/other.bin"))
    }

    override func tearDownWithError() throws {
        try? fm.removeItem(at: root)
    }

    private func size(of name: String, in node: FileNode) -> Int64 {
        node.children.first { $0.name == name }?.size ?? -1
    }

    func testScanCountsHardLinksOnce() {
        let tree = DiskScanner.scan(url: root, progress: ScanProgress())
        let one = DiskScanner.directorySize(root.appendingPathComponent("a"))!
        let other = DiskScanner.directorySize(root.appendingPathComponent("c"))! - one

        XCTAssertEqual(tree.size, one + other, "il totale deve contare il file collegato una volta sola")
        XCTAssertEqual(DiskScanner.directorySize(root), one + other, "anche directorySize")
        let counted = ["a", "b", "c"].map { dir in
            tree.children.first { $0.name == dir }!.children.first { $0.name == "big.bin" }!.size
        }
        XCTAssertEqual(counted.filter { $0 > 0 }.count, 1, "solo uno dei tre collegamenti è contato: \(counted)")
    }

    func testLiveRefreshKeepsSingleCountAndTakesOverAfterDelete() throws {
        let links = HardLinkRegistry()
        let tree = DiskScanner.scan(url: root, progress: ScanProgress(), links: links)
        let total = tree.size
        let owner = try XCTUnwrap(["a", "b", "c"].first { dir in
            (tree.children.first { $0.name == dir }?.children.first { $0.name == "big.bin" }?.size ?? 0) > 0
        })

        // Rileggere una cartella non deve cambiare l'attribuzione.
        for dir in ["a", "b", "c"] {
            let entries = try XCTUnwrap(DiskScanner.refreshListing(
                of: root.appendingPathComponent(dir), knownDirectories: [], links: links))
            let big = try XCTUnwrap(entries.first { $0.name == "big.bin" })
            XCTAssertEqual(big.size > 0, dir == owner, "cartella \(dir)")
        }

        // Eliminato il collegamento contato, un altro prende il suo posto.
        try fm.removeItem(at: root.appendingPathComponent(owner).appendingPathComponent("big.bin"))
        let remaining = ["a", "b", "c"].filter { $0 != owner }
        let sizes = try remaining.map { dir in
            try XCTUnwrap(DiskScanner.refreshListing(of: root.appendingPathComponent(dir), knownDirectories: [], links: links)?
                .first { $0.name == "big.bin" }).size
        }
        XCTAssertEqual(sizes.filter { $0 > 0 }.count, 1, "dopo l'eliminazione deve contarne esattamente uno: \(sizes)")
        XCTAssertGreaterThan(total, 2_000_000)
    }
}
