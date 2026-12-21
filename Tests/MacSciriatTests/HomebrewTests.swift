import XCTest
@testable import MacSciriat

final class HomebrewTests: XCTestCase {
    func testParsePackages() {
        let json = """
        {
          "formulae": [
            { "name": "ffmpeg", "full_name": "ffmpeg", "desc": "Play, record, convert", "outdated": true, "pinned": false,
              "installed": [
                { "version": "7.1", "installed_on_request": true, "time": 1700000000,
                  "runtime_dependencies": [ { "full_name": "x265" }, { "full_name": "lame" } ] },
                { "version": "7.1_1", "installed_on_request": true, "time": 1710000000,
                  "runtime_dependencies": [ { "full_name": "x265" } ] }
              ] },
            { "name": "x265", "full_name": "x265", "desc": "H.265 encoder", "outdated": false,
              "installed": [ { "version": "4.1", "installed_on_request": false, "runtime_dependencies": [] } ] },
            { "name": "tool", "full_name": "someone/tap/tool", "desc": "",
              "installed": [ { "version": "1.0", "installed_on_request": true, "runtime_dependencies": [] } ] },
            { "name": "gone", "full_name": "gone", "installed": [] }
          ],
          "casks": [
            { "token": "qt-creator", "name": ["Qt Creator"], "desc": "IDE", "installed": "16.0.0",
              "outdated": false, "auto_updates": false, "installed_time": 1749749592,
              "artifacts": [ { "app": ["Qt Creator.app"], "target": "/Applications/Qt Creator.app" } ] },
            { "token": "foo", "name": [], "installed": "1.2",
              "artifacts": [ { "app": ["Foo.app", { "target": "Bar.app" }, "Baz.app"] }, { "binary": ["foo"] } ] },
            { "token": "notinstalled", "installed": null }
          ]
        }
        """
        let (formulae, casks) = BrewParser.packages(from: Data(json.utf8))
        XCTAssertEqual(formulae.map(\.name), ["ffmpeg", "x265", "someone/tap/tool"])
        let ffmpeg = formulae[0]
        XCTAssertEqual(ffmpeg.versions, ["7.1", "7.1_1"])
        XCTAssertTrue(ffmpeg.installedOnRequest)
        XCTAssertTrue(ffmpeg.outdated)
        XCTAssertEqual(ffmpeg.dependencies, ["lame", "x265"])
        XCTAssertEqual(ffmpeg.installedAt, Date(timeIntervalSince1970: 1_710_000_000))
        XCTAssertEqual(formulae[1].dependents, ["ffmpeg"])
        XCTAssertFalse(formulae[1].installedOnRequest)
        XCTAssertEqual(formulae[2].shortName, "tool")

        XCTAssertEqual(casks.map(\.token), ["qt-creator", "foo"])
        XCTAssertEqual(casks[0].name, "Qt Creator")
        XCTAssertEqual(casks[0].appPaths, ["/Applications/Qt Creator.app"])
        XCTAssertEqual(casks[1].name, "foo")
        XCTAssertEqual(casks[1].appPaths, ["/Applications/Bar.app", "/Applications/Baz.app"])
    }

    func testCleanupPaths() {
        let output = """
        Would remove: /opt/homebrew/Cellar/aom/3.12.0 (24 files, 10.3MB)
        Would remove: /Users/me/Library/Caches/Homebrew/abseil--20260817.0 (1.9MB)
        Would remove: /Users/me/Library/Caches/Homebrew/downloads/a b (c).tar.gz (3KB)
        Would remove: /opt/homebrew/Library/Homebrew/vendor/portable-ruby/4.0.7 (1,707 files, 34.6MB)
        ==> This operation would free approximately 2.1GB of disk space.
        """
        let paths = BrewParser.cleanupPaths(from: output)
        XCTAssertEqual(paths.map(\.path), [
            "/opt/homebrew/Cellar/aom/3.12.0",
            "/Users/me/Library/Caches/Homebrew/abseil--20260817.0",
            "/Users/me/Library/Caches/Homebrew/downloads/a b (c).tar.gz",
            "/opt/homebrew/Library/Homebrew/vendor/portable-ruby/4.0.7",
        ])
        let plan = BrewParser.classify(paths, cache: "/Users/me/Library/Caches/Homebrew")
        XCTAssertEqual(plan.oldVersions.count, 1)
        XCTAssertEqual(plan.downloads.count, 2)
        XCTAssertEqual(plan.other.count, 1)
    }

    func testAutoremoveNames() {
        let output = """
        ==> Would autoremove 3 unneeded formulae:
        aribb24
        icu4c@76
        zimg
        """
        XCTAssertEqual(BrewParser.autoremoveNames(from: output), ["aribb24", "icu4c@76", "zimg"])
        XCTAssertEqual(BrewParser.autoremoveNames(from: ""), [])
    }
}
