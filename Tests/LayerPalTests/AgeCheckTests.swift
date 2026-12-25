@testable import LayerPal
import XCTest

@MainActor
final class AgeCheckTests: XCTestCase {
    private let suite = "AgeCheckTests"
    private var defaults: UserDefaults!
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUp() async throws {
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    private func launch(required: Bool = true, at date: Date? = nil) async -> AgeCheck {
        let check = AgeCheck(defaults: defaults) { required }
        await check.begin(now: date ?? now)
        return check
    }

    private var storedKeys: Set<String> { Set((defaults.persistentDomain(forName: suite) ?? [:]).keys) }

    func testNoLawMeansNobodyIsAskedAndNothingIsKept() async {
        let check = await launch(required: false)
        await check.ask(now: now) { XCTFail("Asked where no law applies") }
        XCTAssertFalse(check.needsAnswer)
        XCTAssertTrue(storedKeys.isEmpty)
    }

    func testAsksOnceADayAndKeepsOnlyTheTime() async {
        var asked = 0
        let first = await launch()
        XCTAssertTrue(first.needsAnswer)
        await first.ask(now: now) { asked += 1 }
        await first.ask(now: now) { asked += 1 }
        XCTAssertEqual(asked, 1)
        XCTAssertFalse(first.needsAnswer)
        XCTAssertEqual(storedKeys, [AgeCheck.lastAnswerKey])

        let soon = await launch(at: now.addingTimeInterval(3600))
        XCTAssertFalse(soon.needsAnswer)
        let nextDay = await launch(at: now.addingTimeInterval(25 * 3600))
        XCTAssertTrue(nextDay.needsAnswer)
    }

    func testAnErrorStoresNothingAndTheNextLaunchAsksAgain() async {
        let check = await launch()
        await check.ask(now: now) { throw URLError(.notConnectedToInternet) }
        XCTAssertFalse(check.needsAnswer)
        XCTAssertTrue(storedKeys.isEmpty)
        let nextLaunch = await launch()
        XCTAssertTrue(nextLaunch.needsAnswer)
    }

    func testNotKnowingWhetherALawAppliesAsksNothing() async {
        let check = AgeCheck(defaults: defaults) { throw URLError(.unknown) }
        await check.begin(now: now)
        XCTAssertFalse(check.needsAnswer)
        XCTAssertTrue(storedKeys.isEmpty)
    }
}
