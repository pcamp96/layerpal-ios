@testable import LayerPal
import XCTest

final class PlateTagLinkTests: XCTestCase {
    private let token = "Abc123_-Abc123_-Abc123_-Abc123_-" // 32 chars, URL-safe base64

    func testReadsTheServersLink() {
        XCTAssertEqual(PlateTagLink.parse("https://farm.example.com/api/v1/plate/12/\(token)"),
                       PlateTagLink(printerId: 12, token: token))
    }

    func testAcceptsHttpPortsSubPathsTrailingSlashQueryAndWhitespace() {
        let expected = PlateTagLink(printerId: 3, token: token)
        XCTAssertEqual(PlateTagLink.parse("http://192.168.0.22:8008/api/v1/plate/3/\(token)"), expected)
        XCTAssertEqual(PlateTagLink.parse("https://example.com/bambuddy/api/v1/plate/3/\(token)/"), expected)
        XCTAssertEqual(PlateTagLink.parse("https://example.com/api/v1/plate/3/\(token)?format=json"), expected)
        XCTAssertEqual(PlateTagLink.parse("  https://example.com/api/v1/plate/3/\(token)\n"), expected)
    }

    func testRejectsOtherCodes() {
        XCTAssertNil(PlateTagLink.parse("https://example.com/inventory?spool=42"))
        XCTAssertNil(PlateTagLink.parse("42"))
        XCTAssertNil(PlateTagLink.parse("web+spoolman:s-42"))
        XCTAssertNil(PlateTagLink.parse("https://example.com/api/v1/archives/confirm/\(token)/good"))
        XCTAssertNil(PlateTagLink.parse("/api/v1/plate/3/\(token)"), "needs a host")
        XCTAssertNil(PlateTagLink.parse("layerpal://api/v1/plate/3/\(token)"), "http(s) only")
    }

    func testRejectsBadIdsAndTokens() {
        XCTAssertNil(PlateTagLink.parse("https://e.com/api/v1/plate/0/\(token)"))
        XCTAssertNil(PlateTagLink.parse("https://e.com/api/v1/plate/-1/\(token)"))
        XCTAssertNil(PlateTagLink.parse("https://e.com/api/v1/plate/x/\(token)"))
        XCTAssertNil(PlateTagLink.parse("https://e.com/api/v1/plate/3/short"))
        XCTAssertNil(PlateTagLink.parse("https://e.com/api/v1/plate/3/\(token)/extra"))
        XCTAssertNil(PlateTagLink.parse("https://e.com/api/v1/plate/3/has%20space\(token)"))
    }

    func testDecodesTheServersJSON() throws {
        let json = #"{"printer_id":3,"printer_name":"Shifu","location":"Rack 1","state":"FINISH","awaiting_plate_clear":true}"#
        let info = try APIClient.shared.decoder().decode(PlateTagInfo.self, from: Data(json.utf8))
        XCTAssertEqual(info, PlateTagInfo(printerId: 3, printerName: "Shifu", location: "Rack 1", state: "FINISH", awaitingPlateClear: true))
    }
}
