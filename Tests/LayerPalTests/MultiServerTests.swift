import XCTest
@testable import LayerPal

/// Two servers side by side: the version gate, and printers that share a name.
final class MultiServerTests: XCTestCase {
    private let work = ServerProfile(id: UUID(), name: "Shop", url: URL(string: "https://shop.example.com")!)
    private let home = ServerProfile(id: UUID(), name: "Garage", url: URL(string: "https://garage.example.com")!)

    private func printer(_ id: Int, _ name: String) -> Printer {
        Printer(id: id, name: name, model: "P1S", location: nil, isActive: true, serialNumber: nil)
    }

    // MARK: Version gate

    func testVersionComponents() {
        XCTAssertEqual(ServerVersion.components("1.4.1b1"), [1, 4, 1])
        XCTAssertEqual(ServerVersion.components("v1.3.0"), [1, 3, 0])
        XCTAssertEqual(ServerVersion.components("1.2.5.7"), [1, 2, 5, 7])
        XCTAssertEqual(ServerVersion.components("dev"), [])
    }

    func testTooOld() {
        XCTAssertTrue(ServerVersion.isTooOld("1.2.9"))
        XCTAssertTrue(ServerVersion.isTooOld("1.2"))
        XCTAssertTrue(ServerVersion.isTooOld("0.9.0"))
        XCTAssertFalse(ServerVersion.isTooOld("1.3.0"))
        XCTAssertFalse(ServerVersion.isTooOld("1.3"))
        XCTAssertFalse(ServerVersion.isTooOld("1.4.1b1"))
        XCTAssertFalse(ServerVersion.isTooOld("2.0.0"))
        // An unknown format is left to the server.
        XCTAssertFalse(ServerVersion.isTooOld("dev"))
        XCTAssertFalse(ServerVersion.isTooOld(""))
    }

    // MARK: Same printer name on two servers

    func testPrintItemIdsIncludeServer() {
        let a = PrintItem(printer: "Bench", server: work.key, phase: "printing", progress: 10, layer: 1, totalLayers: 10,
                          startAt: 0, finishAt: 0, jobName: "a")
        var b = a
        b.server = home.key
        XCTAssertNotEqual(a.id, b.id)
        var single = a
        single.server = nil
        XCTAssertEqual(single.id, "Bench")
    }

    func testCardKeepsBothSameNamedPrinters() {
        let snapshot = PrinterStatusSnapshot(phase: "printing", progress: 40, remainingMinutes: 30, layer: 4, totalLayers: 10,
                                             jobName: "bracket")
        let state = PrintsActivityAttributes.ContentState.from([("Bench", work.key, snapshot), ("Bench", home.key, snapshot)])
        XCTAssertEqual(state.printing, 2)
        XCTAssertEqual(state.prints.count, 2)
        XCTAssertEqual(Set(state.prints.map(\.id)).count, 2)
        XCTAssertEqual(Set(state.prints.compactMap(\.server)), [work.key, home.key])
    }

    func testPrinterRefsDifferAcrossServers() {
        let a = FarmHub.Item(server: work, printer: printer(1, "Bench"))
        let b = FarmHub.Item(server: home, printer: printer(1, "Bench"))
        XCTAssertNotEqual(a.id, b.id)
    }

    func testNotificationOpensSendersPrinter() {
        let a = FarmHub.Item(server: work, printer: printer(1, "Bench"))
        let b = FarmHub.Item(server: home, printer: printer(7, "Bench"))
        // The sending server wins, whichever is active.
        XCTAssertEqual(FarmHub.pick([a, b], serverKey: home.key, activeID: work.id), b)
        XCTAssertEqual(FarmHub.pick([a, b], serverKey: work.key.uppercased(), activeID: home.id), a)
        // No server in the payload (older relay): the active server's printer.
        XCTAssertEqual(FarmHub.pick([a, b], serverKey: nil, activeID: home.id), b)
        // An unknown key falls back the same way.
        XCTAssertEqual(FarmHub.pick([a, b], serverKey: "gone", activeID: work.id), a)
        XCTAssertNil(FarmHub.pick([], serverKey: home.key, activeID: home.id))
    }
}
