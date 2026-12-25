@testable import LayerPal
import XCTest

/// A relay from before a phone could have more than one server: one entry, `server_key` ignored, and any
/// request without a server address clears the entry.
private final class OlderRelay: RelayServerRequests {
    var entry: String?
    init(entry: String?) { self.entry = entry }
    func setPollCredentials(for profile: ServerProfile, apiKey _: String) async throws { entry = profile.url.absoluteString }
    func adoptOriginalServer(as _: ServerProfile) async throws { entry = nil }
    func removePollCredentials(serverKey _: String) async throws { entry = nil }
}

/// The current relay: an entry per server, "" for one from before servers had keys.
private final class CurrentRelay: RelayServerRequests {
    var entries: [String: String]
    var error: Error?
    init(_ entries: [String: String]) { self.entries = entries }
    var polled: [String] { entries.keys.sorted() }

    func setPollCredentials(for profile: ServerProfile, apiKey _: String) async throws {
        if let error { throw error }
        entries[profile.key] = profile.url.absoluteString
    }

    func adoptOriginalServer(as profile: ServerProfile) async throws {
        if let error { throw error }
        if let original = entries.removeValue(forKey: "") { entries[profile.key] = entries[profile.key] ?? original }
    }

    func removePollCredentials(serverKey: String) async throws {
        if let error { throw error }
        entries[serverKey] = nil
    }
}

private final class NoKeys: APIKeyStore {
    func key(account _: String) -> String? { nil }
    func setKey(_: String?, account _: String) {}
    func legacyKey() -> String? { nil }
    func removeLegacyKey() {}
}

final class RelayServerSyncTests: XCTestCase {
    private let home = "https://home.example.com/"
    private let shop = "https://shop.example.com/"
    private var suiteName = ""
    private var store: ServerStore!

    override func setUp() {
        suiteName = "RelayServerSyncTests-\(UUID().uuidString)"
        store = ServerStore(defaults: UserDefaults(suiteName: suiteName)!, keys: NoKeys())
    }

    override func tearDown() {
        UserDefaults().removePersistentDomain(forName: suiteName)
    }

    /// The single-server app's settings, migrated to a server.
    private func upgraded() throws -> ServerProfile {
        UserDefaults(suiteName: suiteName)!.set(home, forKey: "serverURL")
        return try XCTUnwrap(store.migrateIfNeeded())
    }

    private func sync(_ relay: RelayServerRequests, polled: [String]?) -> RelayServerSync {
        RelayServerSync(store: store, relay: relay, polled: polled)
    }

    func testOnlyAnOlderRelaysAnswerHasNoPolledServers() throws {
        let older = #"{"relay_token":"t","webhook_url":"https://relay.example.com/v1/hook/t","push_ready":true,"polling":true}"#
        XCTAssertNil(try RelayClient.Registration(json: Data(older.utf8)).polledServers)
        let current = #"{"relay_token":"t","webhook_url":"https://relay.example.com/v1/hook/t","push_ready":true,"polling":false,"polled_servers":[]}"#
        XCTAssertEqual(try RelayClient.Registration(json: Data(current.utf8)).polledServers, [])
    }

    func testAnOlderRelayKeepsItsEntryAndTheAdoptionWaitsForItsUpdate() async throws {
        let server = try upgraded()
        let older = OlderRelay(entry: home)
        let none = await sync(older, polled: nil).adoptOriginalServer()
        XCTAssertNil(none)
        XCTAssertEqual(older.entry, home)
        XCTAssertEqual(store.relayAdoptionServerID, server.id)

        // The relay is updated; its migration files the phone's one entry under "".
        let current = CurrentRelay(["": home])
        let adopted = await sync(current, polled: current.polled).adoptOriginalServer()
        XCTAssertEqual(adopted, server.id)
        XCTAssertEqual(current.entries, [server.key: home])
        XCTAssertNil(store.relayAdoptionServerID)
    }

    func testRemovingAnotherServerLeavesAnOlderRelaysEntry() async throws {
        _ = try upgraded()
        let second = store.add(name: "Shop", url: URL(string: shop)!)
        let older = OlderRelay(entry: home)
        await sync(older, polled: nil).remove(second)
        XCTAssertEqual(older.entry, home)
    }

    func testRemovingTheServerAnOlderRelayChecksStopsIt() async throws {
        let server = try upgraded()
        let older = OlderRelay(entry: home)
        await sync(older, polled: nil).remove(server)
        XCTAssertNil(older.entry)
    }

    func testAnOlderRelaysEntryIsNotReplacedByASecondServer() async throws {
        _ = try upgraded()
        let second = store.add(name: "Shop", url: URL(string: shop)!)
        let older = OlderRelay(entry: home)
        let given = await sync(older, polled: nil).setPollCredentials(for: second, apiKey: "bb_k")
        XCTAssertFalse(given)
        XCTAssertEqual(older.entry, home)
    }

    func testAServerGivenToAnOlderRelayIsAdoptedOnceItIsUpdated() async throws {
        // A new install, so there is nothing migrated.
        let server = store.add(name: "Home", url: URL(string: home)!)
        let older = OlderRelay(entry: nil)
        let given = await sync(older, polled: nil).setPollCredentials(for: server, apiKey: "bb_k")
        XCTAssertTrue(given)
        XCTAssertEqual(older.entry, home)

        let current = CurrentRelay(["": home])
        _ = await sync(current, polled: current.polled).adoptOriginalServer()
        XCTAssertEqual(current.entries, [server.key: home])
    }

    func testACurrentRelayChecksEveryServerUntilItIsRemoved() async throws {
        let first = store.add(name: "Home", url: URL(string: home)!)
        let second = store.add(name: "Shop", url: URL(string: shop)!)
        let current = CurrentRelay([:])
        for server in [first, second] {
            let given = await sync(current, polled: current.polled).setPollCredentials(for: server, apiKey: "bb_k")
            XCTAssertTrue(given)
        }
        XCTAssertEqual(current.entries, [first.key: home, second.key: shop])
        XCTAssertNil(store.relayAdoptionServerID)
        await sync(current, polled: current.polled).remove(second)
        XCTAssertEqual(current.entries, [first.key: home])
    }

    func testAServerRemovedWhileTheRelayCouldNotBeToldIsRemovedLater() async throws {
        let first = store.add(name: "Home", url: URL(string: home)!)
        let second = store.add(name: "Shop", url: URL(string: shop)!)
        let current = CurrentRelay(["": home, first.key: home, second.key: shop])
        // No answer from the relay yet, so it could be an older one.
        await sync(current, polled: nil).remove(second)
        store.remove(second.id)
        XCTAssertNotNil(current.entries[second.key])
        await sync(current, polled: current.polled).removeForgottenServers()
        XCTAssertEqual(current.entries, ["": home, first.key: home])
    }

    func testAdoptionIsKeptWhenTheRelayCannotBeReached() async throws {
        let server = try upgraded()
        let current = CurrentRelay(["": home])
        current.error = URLError(.notConnectedToInternet)
        _ = await sync(current, polled: current.polled).adoptOriginalServer()
        XCTAssertEqual(store.relayAdoptionServerID, server.id)
        // It answered, and won't: asking again changes nothing.
        current.error = APIError.http(503, "polling not configured")
        _ = await sync(current, polled: current.polled).adoptOriginalServer()
        XCTAssertNil(store.relayAdoptionServerID)
    }
}
