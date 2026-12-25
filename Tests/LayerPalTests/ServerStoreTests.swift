@testable import LayerPal
import Security
import XCTest

/// In-memory stand-in for the shared keychain. Account "" plays the single-server app's key.
private final class MemoryKeyStore: APIKeyStore {
    var items: [String: String] = [:]
    func key(account: String) -> String? { items[account] }
    func setKey(_ key: String?, account: String) { items[account] = key }
    func legacyKey() -> String? { items[""] }
    func removeLegacyKey() { items[""] = nil }
}

final class ServerStoreTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!
    private var keys: MemoryKeyStore!
    private var store: ServerStore!

    override func setUp() {
        suiteName = "ServerStoreTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        keys = MemoryKeyStore()
        store = ServerStore(defaults: defaults, keys: keys)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
    }

    // MARK: Migration

    func testSingleServerInstallBecomesTheFirstProfileWithItsKeyAndWebhook() throws {
        defaults.set("https://farm.example.com/", forKey: "serverURL")
        defaults.set("https://farm.example.com/", forKey: "webhookInstalledFor")
        keys.items[""] = "bb_test_key"

        let migrated = try XCTUnwrap(store.migrateIfNeeded())

        XCTAssertEqual(store.profiles, [migrated])
        XCTAssertEqual(store.active, migrated)
        XCTAssertEqual(migrated.url.absoluteString, "https://farm.example.com/")
        XCTAssertEqual(migrated.name, "farm.example.com")
        XCTAssertEqual(store.apiKey(for: migrated.id), "bb_test_key")
        XCTAssertTrue(store.webhookInstalled(for: migrated))
        XCTAssertEqual(store.legacyWebhookServerID, migrated.id)
        // The relay is asked once to file the single-server app's entry under this server.
        XCTAssertEqual(store.relayAdoptionServerID, migrated.id)
        // The old single-server settings are gone, so this never runs twice.
        XCTAssertNil(keys.items[""])
        XCTAssertNil(defaults.string(forKey: "serverURL"))
        XCTAssertNil(defaults.string(forKey: "webhookInstalledFor"))
    }

    func testMigrationRunsOnce() throws {
        defaults.set("https://farm.example.com/", forKey: "serverURL")
        keys.items[""] = "bb_test_key"
        let first = try XCTUnwrap(store.migrateIfNeeded())
        // Something writes the legacy address again (an old build, say): profiles already exist.
        defaults.set("https://other.example.com/", forKey: "serverURL")
        XCTAssertNil(store.migrateIfNeeded())
        XCTAssertEqual(store.profiles, [first])
    }

    func testFreshInstallHasNothingToMigrate() {
        XCTAssertNil(store.migrateIfNeeded())
        XCTAssertTrue(store.profiles.isEmpty)
        XCTAssertNil(store.active)
        XCTAssertNil(store.relayAdoptionServerID)
    }

    func testRemovingTheMigratedServerForgetsItsRelayState() throws {
        defaults.set("https://farm.example.com/", forKey: "serverURL")
        defaults.set("https://farm.example.com/", forKey: "webhookInstalledFor")
        let migrated = try XCTUnwrap(store.migrateIfNeeded())
        store.remove(migrated.id)
        XCTAssertNil(store.legacyWebhookServerID)
        XCTAssertNil(store.relayAdoptionServerID)
        XCTAssertNil(store.webhookInstalledFor(migrated.id))
    }

    func testServerWithLoginOffMigratesWithoutAKey() throws {
        defaults.set("http://192.168.1.20:8000/", forKey: "serverURL")
        let migrated = try XCTUnwrap(store.migrateIfNeeded())
        XCTAssertNil(store.apiKey(for: migrated.id))
        XCTAssertFalse(store.webhookInstalled(for: migrated))
    }

    func testWebhookInstalledForAnotherAddressIsNotCarriedOver() throws {
        defaults.set("https://new.example.com/", forKey: "serverURL")
        defaults.set("https://old.example.com/", forKey: "webhookInstalledFor")
        let migrated = try XCTUnwrap(store.migrateIfNeeded())
        XCTAssertFalse(store.webhookInstalled(for: migrated))
        XCTAssertNil(store.legacyWebhookServerID)
    }

    // MARK: Keys per profile

    func testEachServerHasItsOwnKey() {
        let work = store.add(name: "Work", url: URL(string: "https://work.example.com/")!)
        let home = store.add(name: "Home", url: URL(string: "https://home.example.com/")!)
        store.setAPIKey("bb_work", for: work.id)
        store.setAPIKey(" bb_home\n", for: home.id)

        XCTAssertEqual(store.apiKey(for: work.id), "bb_work")
        XCTAssertEqual(store.apiKey(for: home.id), "bb_home")
        XCTAssertEqual(keys.items[work.id.uuidString], "bb_work")

        var request = URLRequest(url: home.url)
        store.authorize(&request, for: home)
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-API-Key"), "bb_home")

        store.remove(work.id)
        XCTAssertNil(keys.items[work.id.uuidString])
        XCTAssertEqual(store.apiKey(for: home.id), "bb_home")
        XCTAssertEqual(store.active, home)
    }

    func testKeychainItemsUseTheSharedServiceWithTheProfileIdAsAccount() {
        let id = UUID()
        let keychain = KeychainAPIKeyStore(service: "com.example.layerpal.apikey", accessGroup: "ABCDE12345.com.example.layerpal.shared")
        let query = keychain.query(account: id.uuidString)
        XCTAssertEqual(query[kSecAttrService as String] as? String, "com.example.layerpal.apikey")
        XCTAssertEqual(query[kSecAttrAccount as String] as? String, id.uuidString)
        XCTAssertEqual(query[kSecAttrAccessGroup as String] as? String, "ABCDE12345.com.example.layerpal.shared")
        XCTAssertEqual(query[kSecClass as String] as? String, kSecClassGenericPassword as String)
    }

    // MARK: Profiles

    func testActiveFallsBackToTheFirstServer() {
        let work = store.add(name: "Work", url: URL(string: "https://work.example.com/")!)
        let home = store.add(name: "Home", url: URL(string: "https://home.example.com/")!)
        XCTAssertEqual(store.active, work)
        store.activeID = home.id
        XCTAssertEqual(store.active, home)
        store.activeID = UUID()
        XCTAssertEqual(store.active, work)
    }

    func testReorder() {
        let a = store.add(name: "A", url: URL(string: "https://a.example.com/")!)
        let b = store.add(name: "B", url: URL(string: "https://b.example.com/")!)
        let c = store.add(name: "C", url: URL(string: "https://c.example.com/")!)
        store.move(fromOffsets: IndexSet(integer: 2), toOffset: 0)
        XCTAssertEqual(store.profiles.map(\.id), [c.id, a.id, b.id])
        store.move(fromOffsets: IndexSet(integer: 0), toOffset: 3)
        XCTAssertEqual(store.profiles.map(\.id), [a.id, b.id, c.id])
    }

    @MainActor
    func testMovingOneServerUpOrDown() {
        let list = ServerList(store: store)
        let a = list.add(name: "A", url: URL(string: "https://a.example.com/")!)
        let b = list.add(name: "B", url: URL(string: "https://b.example.com/")!)
        let c = list.add(name: "C", url: URL(string: "https://c.example.com/")!)
        list.move(a.id, by: 1)
        XCTAssertEqual(list.servers.map(\.id), [b.id, a.id, c.id])
        list.move(c.id, by: -1)
        XCTAssertEqual(list.servers.map(\.id), [b.id, c.id, a.id])
        list.move(b.id, by: -1)
        list.move(a.id, by: 1)
        XCTAssertEqual(list.servers.map(\.id), [b.id, c.id, a.id], "the ends stay put")
        XCTAssertEqual(store.profiles.map(\.id), [b.id, c.id, a.id], "the order is saved")
    }

    func testMatchingAnAddressPicksTheServerItBelongsTo() {
        let root = store.add(name: "Root", url: URL(string: "https://example.com/")!)
        let sub = store.add(name: "Sub", url: URL(string: "https://example.com/bambuddy/")!)
        XCTAssertEqual(store.profile(matching: URL(string: "https://example.com/bambuddy/api/v1/archives/3/photo")!), sub)
        XCTAssertEqual(store.profile(matching: URL(string: "https://example.com/api/v1/archives/3/photo")!), root)
        XCTAssertNil(store.profile(matching: URL(string: "https://other.example.com/api/v1/x")!))
        XCTAssertEqual(store.profile(key: sub.key.uppercased()), sub)
    }
}
