import XCTest
@testable import LayerPal

/// Spool label QR payloads, read as Bambuddy 1.3.0's "Assign by QR" reads them
/// (frontend/src/utils/qrAssignTarget.ts), and its material check (utils/assignMismatch.ts).
final class SpoolQRTests: XCTestCase {
    private func bambuddy(_ id: Int) -> ScannedSpool { ScannedSpool(source: .bambuddy, id: id) }
    private func spoolman(_ id: Int) -> ScannedSpool { ScannedSpool(source: .spoolman, id: id) }

    // MARK: Bambuddy labels

    func testBambuddyDeepLinks() {
        XCTAssertEqual(SpoolQR.parse("https://bambuddy.local/inventory?spool=42"), bambuddy(42))
        XCTAssertEqual(SpoolQR.parse("http://192.168.0.21:8000/inventory?spool=7"), bambuddy(7))
        XCTAssertEqual(SpoolQR.parse("https://farm.example.com/inventory?view=grid&spool=13&x=1"), bambuddy(13))
        // A hash router keeps the query in the fragment; the fallback match finds it.
        XCTAssertEqual(SpoolQR.parse("https://farm.example.com/#/inventory?spool=9"), bambuddy(9))
        // Surrounding whitespace from the scanner is ignored.
        XCTAssertEqual(SpoolQR.parse("  https://bambuddy.local/inventory?spool=42\n"), bambuddy(42))
    }

    func testBambuddyBareForms() {
        XCTAssertEqual(SpoolQR.parse("42"), bambuddy(42))
        XCTAssertEqual(SpoolQR.parse("007"), bambuddy(7))
        XCTAssertEqual(SpoolQR.parse("?spool=42"), bambuddy(42))
        XCTAssertEqual(SpoolQR.parse("spool=42"), bambuddy(42))
        XCTAssertEqual(SpoolQR.parse("inventory?foo=bar&spool=5"), bambuddy(5))
    }

    // MARK: Spoolman labels

    func testSpoolmanLabels() {
        XCTAssertEqual(SpoolQR.parse("web+spoolman:s-42"), spoolman(42))
        XCTAssertEqual(SpoolQR.parse("WEB+SPOOLMAN:S-42"), spoolman(42))
        XCTAssertEqual(SpoolQR.parse("https://spoolman.local:7912/spool/show/42"), spoolman(42))
        XCTAssertEqual(SpoolQR.parse("http://spoolman.local/spool/show/42/"), spoolman(42))
        XCTAssertEqual(SpoolQR.parse("https://spoolman.local/spool/show/42?tab=info"), spoolman(42))
        XCTAssertEqual(SpoolQR.parse("/spool/show/8"), spoolman(8))
    }

    /// A payload marked as Spoolman's is a Spoolman label or nothing, never a Bambuddy id.
    func testSpoolmanMarkedPayloadsDontFallBack() {
        XCTAssertNil(SpoolQR.parse("web+spoolman:s-x?spool=5"))
        XCTAssertNil(SpoolQR.parse("web+spoolman:f-3")) // a filament label, not a spool
        XCTAssertNil(SpoolQR.parse("web+spoolman:s-42?extra=1"))
        XCTAssertNil(SpoolQR.parse("https://spoolman.local/spool/show/abc?spool=5"))
        XCTAssertNil(SpoolQR.parse("https://spoolman.local/spool/show/42/edit"))
    }

    // MARK: Rejected

    func testZeroAndNegativeIds() {
        XCTAssertNil(SpoolQR.parse("0"))
        XCTAssertNil(SpoolQR.parse("-5"))
        XCTAssertNil(SpoolQR.parse("spool=0"))
        XCTAssertNil(SpoolQR.parse("spool=-5"))
        XCTAssertNil(SpoolQR.parse("https://bambuddy.local/inventory?spool=0"))
        XCTAssertNil(SpoolQR.parse("https://bambuddy.local/inventory?spool=-5"))
        XCTAssertNil(SpoolQR.parse("web+spoolman:s-0"))
        XCTAssertNil(SpoolQR.parse("web+spoolman:s--1"))
        XCTAssertNil(SpoolQR.parse("https://spoolman.local/spool/show/0"))
    }

    func testNonIntegerIds() {
        XCTAssertNil(SpoolQR.parse("4.5"))
        XCTAssertNil(SpoolQR.parse("https://bambuddy.local/inventory?spool=1.5"))
        XCTAssertNil(SpoolQR.parse("https://bambuddy.local/inventory?spool=abc"))
        XCTAssertNil(SpoolQR.parse("99999999999999999999")) // overflows
        XCTAssertNil(SpoolQR.parse("9007199254740992")) // past JavaScript's safe-integer range, as Bambuddy rejects
        XCTAssertEqual(SpoolQR.parse("9007199254740991"), bambuddy(9_007_199_254_740_991))
    }

    func testUnrelatedCodes() {
        XCTAssertNil(SpoolQR.parse(""))
        XCTAssertNil(SpoolQR.parse("   "))
        XCTAssertNil(SpoolQR.parse("hello"))
        XCTAssertNil(SpoolQR.parse("https://example.com"))
        XCTAssertNil(SpoolQR.parse("https://bambuddy.local/inventory"))
        XCTAssertNil(SpoolQR.parse("https://bambuddy.local/inventory?spool="))
        XCTAssertNil(SpoolQR.parse("https://bambuddy.local/inventory?spoolid=42"))
        XCTAssertNil(SpoolQR.parse("myspool=5"))
        XCTAssertNil(SpoolQR.parse("WIFI:S:Workshop;T:WPA;P:secret;;"))
    }

    // MARK: Inventory mode

    func testAssignableIdByMode() {
        // Bambuddy labels carry the id of whichever inventory printed them, so both modes take them.
        XCTAssertEqual(SpoolQR.assignableId(bambuddy(42), spoolman: false), 42)
        XCTAssertEqual(SpoolQR.assignableId(bambuddy(42), spoolman: true), 42)
        // Spoolman's own labels only mean something when Bambuddy uses Spoolman.
        XCTAssertEqual(SpoolQR.assignableId(spoolman(42), spoolman: true), 42)
        XCTAssertNil(SpoolQR.assignableId(spoolman(42), spoolman: false))
    }

    // MARK: Material check

    func testNoMismatchToAskAbout() {
        XCTAssertNil(MaterialMismatch.find(spoolMaterial: "PLA", spoolProfile: nil, trayType: "PLA", trayProfile: "Bambu PLA Basic"))
        XCTAssertNil(MaterialMismatch.find(spoolMaterial: " pla ", spoolProfile: nil, trayType: "PLA", trayProfile: nil))
        // Empty slot, or a spool the printer can't identify: nothing to compare with.
        XCTAssertNil(MaterialMismatch.find(spoolMaterial: "PETG", spoolProfile: nil, trayType: "", trayProfile: nil))
        XCTAssertNil(MaterialMismatch.find(spoolMaterial: "PETG", spoolProfile: nil, trayType: nil, trayProfile: nil))
    }

    func testMismatchKinds() {
        XCTAssertEqual(MaterialMismatch.find(spoolMaterial: "PETG", spoolProfile: nil, trayType: "PLA", trayProfile: "Bambu PLA Basic")?.kind,
                       .materialProfile)
        XCTAssertEqual(MaterialMismatch.find(spoolMaterial: "PETG", spoolProfile: "Bambu PLA Basic @Bambu Lab X1 Carbon 0.4 nozzle",
                                             trayType: "PLA", trayProfile: "Bambu PLA Basic")?.kind,
                       .material)
        XCTAssertEqual(MaterialMismatch.find(spoolMaterial: "PLA-CF", spoolProfile: nil, trayType: "PLA", trayProfile: "Bambu PLA Basic")?.kind,
                       .partialProfile)
        XCTAssertEqual(MaterialMismatch.find(spoolMaterial: "PLA-CF", spoolProfile: "polymaker pla-cf", trayType: "PLA", trayProfile: "Polymaker PLA-CF")?.kind,
                       .partial)
        // No material on the spool against one in the slot.
        XCTAssertEqual(MaterialMismatch.find(spoolMaterial: nil, spoolProfile: nil, trayType: "PLA", trayProfile: nil)?.kind, .materialProfile)
    }

    func testMismatchDetails() throws {
        // No tray profile: the slot's material stands in for it, as in Bambuddy.
        let mismatch = try XCTUnwrap(MaterialMismatch.find(spoolMaterial: "PETG", spoolProfile: nil, trayType: "PLA", trayProfile: nil))
        XCTAssertEqual(mismatch.spoolMaterial, "PETG")
        XCTAssertEqual(mismatch.trayMaterial, "PLA")
        XCTAssertNil(mismatch.spoolProfile)
        XCTAssertEqual(mismatch.trayProfile, "PLA")

        let text = mismatch.message(slot: "AMS A slot 2")
        XCTAssertTrue(text.contains("\"PETG\""))
        XCTAssertTrue(text.contains("AMS A slot 2"))
        XCTAssertTrue(text.contains("profile \"Unknown\""))
        XCTAssertTrue(text.hasSuffix("The AMS slot will be reconfigured to use the spool's profile."))

        let materialOnly = try XCTUnwrap(MaterialMismatch.find(spoolMaterial: "PETG", spoolProfile: "PLA", trayType: "PLA", trayProfile: nil))
        XCTAssertEqual(materialOnly.kind, .material)
        XCTAssertFalse(materialOnly.message(slot: "External").contains("profile \""))
    }
}
