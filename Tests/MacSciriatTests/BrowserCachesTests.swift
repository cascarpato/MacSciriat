import XCTest
@testable import MacSciriat

final class BrowserCachesTests: XCTestCase {
    private var home: URL!

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("browsers-\(UUID().uuidString)")
        func file(_ path: String, _ bytes: Int = 4096) throws {
            let url = home.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(repeating: 7, count: bytes).write(to: url)
        }
        // Cache da pulire
        try file("Library/Caches/Google/Chrome/Default/Cache/Cache_Data/f_000001", 100_000)
        try file("Library/Caches/Google/Chrome/Default/Code Cache/js/index")
        try file("Library/Application Support/Google/Chrome/GrShaderCache/data_0")
        try file("Library/Application Support/Google/Chrome/component_crx_cache/x.crx")
        try file("Library/Application Support/Google/Chrome/Default/GPUCache/data_1")
        try file("Library/Application Support/Google/Chrome/Profile 2/Service Worker/CacheStorage/abc/1")
        try file("Library/Caches/Firefox/Profiles/abcd.default-release/cache2/entries/1")
        // Dati personali che NON vanno toccati
        try file("Library/Application Support/Google/Chrome/Default/History")
        try file("Library/Application Support/Google/Chrome/Default/Cookies")
        try file("Library/Application Support/Google/Chrome/Default/Extensions/abc/manifest.json")
        try file("Library/Application Support/Google/Chrome/Profile 2/Service Worker/Database/LOG")
        try file("Library/Application Support/Google/Chrome/Local State")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: home)
    }

    func testFindsOnlyCacheFolders() throws {
        let result = BrowserCacheScanner.scan(home: home)
        XCTAssertEqual(result.map(\.id), ["chrome", "firefox"], "ordinati per spazio, solo browser presenti")
        let chrome = try XCTUnwrap(result.first)
        // Percorso relativo alla home finta (che può comparire come /var o /private/var).
        let rel = Set(chrome.targets.map { t in
            String(t.url.path[t.url.path.range(of: "/Library/")!.lowerBound...].dropFirst())
        })
        XCTAssertEqual(rel, [
            "Library/Caches/Google/Chrome/Default",
            "Library/Application Support/Google/Chrome/GrShaderCache",
            "Library/Application Support/Google/Chrome/component_crx_cache",
            "Library/Application Support/Google/Chrome/Default/GPUCache",
            "Library/Application Support/Google/Chrome/Profile 2/Service Worker/CacheStorage",
        ])
        XCTAssertGreaterThan(chrome.size, 100_000)
        for t in chrome.targets {
            for personal in ["History", "Cookies", "Extensions", "Database", "Local State"] {
                XCTAssertFalse(t.url.path.hasSuffix(personal), "\(personal) non deve essere toccato")
            }
        }
    }

    func testTrashKeepsPersonalData() throws {
        let chrome = try XCTUnwrap(BrowserCacheScanner.scan(home: home).first { $0.id == "chrome" })
        XCTAssertEqual(BrowserCacheScanner.trash(chrome), 0)
        let fm = FileManager.default
        let support = home.appendingPathComponent("Library/Application Support/Google/Chrome")
        XCTAssertFalse(fm.fileExists(atPath: support.appendingPathComponent("GrShaderCache").path))
        XCTAssertFalse(fm.fileExists(atPath: home.appendingPathComponent("Library/Caches/Google/Chrome/Default").path))
        for kept in ["Default/History", "Default/Cookies", "Default/Extensions/abc/manifest.json",
                     "Profile 2/Service Worker/Database/LOG", "Local State"] {
            XCTAssertTrue(fm.fileExists(atPath: support.appendingPathComponent(kept).path), "\(kept) eliminato per errore")
        }
        XCTAssertNil(BrowserCacheScanner.scan(home: home).first { $0.id == "chrome" }, "nessuna cache residua")
    }

    /// Sola lettura sul sistema reale.
    func testRealSystemReadOnly() {
        let result = BrowserCacheScanner.scan()
        print("browser:", result.map { "\($0.name) \(formatBytes($0.size)) (\($0.targets.count) cartelle)" })
    }
}
