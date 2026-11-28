import XCTest
@testable import MacSciriat

final class SimulatorsTests: XCTestCase {
    func testParseRuntimes() throws {
        let json = """
        {
          "1A05AF92-3DD2-429B-BD7D-A291A5329F7D" : {
            "build" : "22D8075", "deletable" : true,
            "identifier" : "1A05AF92-3DD2-429B-BD7D-A291A5329F7D",
            "kind" : "Cryptex Disk Image", "lastUsedAt" : "2025-03-26T20:58:07Z",
            "platformIdentifier" : "com.apple.platform.iphonesimulator",
            "runtimeIdentifier" : "com.apple.CoreSimulator.SimRuntime.iOS-18-3",
            "sizeBytes" : 8708125252, "state" : "Ready", "version" : "18.3.1"
          },
          "B2" : {
            "build" : "22S1", "deletable" : false, "identifier" : "B2",
            "platformIdentifier" : "com.apple.platform.watchsimulator",
            "runtimeIdentifier" : "com.apple.CoreSimulator.SimRuntime.watchOS-11-0",
            "sizeBytes" : 1000, "state" : "Ready", "version" : "11.0"
          }
        }
        """
        let r = SimctlParser.runtimes(from: Data(json.utf8))
        XCTAssertEqual(r.count, 2)
        XCTAssertEqual(r[0].title, "iOS 18.3.1")
        XCTAssertEqual(r[0].sizeBytes, 8_708_125_252)
        XCTAssertTrue(r[0].deletable)
        XCTAssertNotNil(r[0].lastUsed)
        XCTAssertEqual(r[1].title, "watchOS 11.0")
        XCTAssertFalse(r[1].deletable)
    }

    func testParseDevices() {
        let json = """
        {"devices": {
          "com.apple.CoreSimulator.SimRuntime.iOS-18-3": [
            {"udid": "A", "name": "iPhone 16", "isAvailable": true, "state": "Shutdown", "dataPathSize": 18337792},
            {"udid": "B", "name": "iPhone SE (3rd generation)", "isAvailable": true, "state": "Booted", "dataPathSize": 718393344}
          ],
          "com.apple.CoreSimulator.SimRuntime.iOS-17-0": [
            {"udid": "C", "name": "iPhone 15", "isAvailable": false, "state": "Shutdown",
             "availabilityError": "runtime profile not found", "dataPathSize": 5}
          ]
        }}
        """
        let d = SimctlParser.devices(from: Data(json.utf8))
        XCTAssertEqual(d.map(\.udid), ["B", "A", "C"], "ordinati per spazio occupato")
        XCTAssertTrue(d[0].isBooted)
        XCTAssertEqual(d[0].runtimeLabel, "iOS 18.3")
        XCTAssertFalse(d[2].isAvailable)
        XCTAssertEqual(d[2].availabilityError, "runtime profile not found")
    }

    /// Sola lettura sul sistema reale.
    @MainActor
    func testRealSystemReadOnly() async throws {
        let model = SimulatorsModel()
        model.refresh()
        let deadline = Date().addingTimeInterval(60)
        while model.lastUpdate == nil && Date() < deadline { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertNotNil(model.lastUpdate)
        print("simctl:", model.availability, "runtime:", model.runtimes.map { "\($0.title) \(formatBytes($0.sizeBytes)) deletable=\($0.deletable)" },
              "dispositivi:", model.devices.count, "dati:", formatBytes(model.devicesSize),
              "non disponibili:", model.unavailableDevices.count)
    }
}
