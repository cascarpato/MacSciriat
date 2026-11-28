import XCTest
@testable import MacSciriat

final class TimeMachineTests: XCTestCase {
    private func snap(_ name: String) -> APFSSnapshot {
        APFSSnapshot(name: name, uuid: UUID().uuidString, volume: "/System/Volumes/Data", purgeable: true, limitsShrink: false)
    }

    func testSnapshotKinds() throws {
        let tm = snap("com.apple.TimeMachine.2026-11-28-101530.local")
        guard case .timeMachine = tm.kind else { return XCTFail("tipo errato") }
        XCTAssertEqual(tm.timeMachineDateString, "2026-11-28-101530")
        let date = try XCTUnwrap(tm.date)
        let c = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        XCTAssertEqual([c.year, c.month, c.day, c.hour, c.minute, c.second], [2026, 11, 28, 10, 15, 30])
        XCTAssertTrue(tm.isDeletable)

        let os = snap("com.apple.os.update-5EAEB3CC027918533FF72C50AB959F1FB19B7F17D4D1B9C09329E5C04E193F54")
        guard case .osUpdate = os.kind else { return XCTFail("tipo errato") }
        XCTAssertFalse(os.isDeletable, "lo snapshot dell'aggiornamento di sistema non va eliminato")
        XCTAssertNil(os.timeMachineDateString)

        guard case .thirdParty("Carbon Copy Cloner") = snap("com.bombich.ccc.ABC.2026-11-01").kind else {
            return XCTFail("CCC non riconosciuto")
        }
    }

    func testShellQuotingForAdmin() {
        // Il comando con apici non deve rompere lo script AppleScript (verifica con osascript senza privilegi).
        let r = Shell.run("/usr/bin/osascript", ["-e", "return \"a'b\""])
        XCTAssertEqual(r.output.trimmingCharacters(in: .whitespacesAndNewlines), "a'b")
    }

    /// Sola lettura sul sistema reale: deve trovare almeno lo snapshot di sistema e riconoscerlo come non eliminabile.
    @MainActor
    func testRealSystemReadOnly() async throws {
        let model = TimeMachineModel()
        model.refresh()
        let deadline = Date().addingTimeInterval(30)
        while model.lastUpdate == nil && Date() < deadline { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertNotNil(model.lastUpdate)
        print("  snapshot:", model.snapshots.map { "\($0.kindLabel) [\($0.volume)] eliminabile=\($0.purgeable)" })
        print("  destinazioni TM:", model.hasDestinations, model.destinations.map(\.title))
        print("  immagini di backup:", model.bundles.map(\.title))
        print("  backup iOS:", model.deviceBackups.count, "leggibili=\(model.deviceBackupsReadable)")
        print("  purgeable:", formatBytes(model.purgeable))
        XCTAssertFalse(model.snapshots.isEmpty)
        XCTAssertTrue(model.snapshots.filter { if case .osUpdate = $0.kind { true } else { false } }.allSatisfy { !$0.isDeletable })
    }
}
