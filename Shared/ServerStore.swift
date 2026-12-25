import Foundation
import Security

/// One Bambuddy server the app is connected to.
struct ServerProfile: Codable, Hashable, Identifiable, Sendable {
    var id: UUID
    /// Shown on printer cards and in the server switcher ("Work", "Home").
    var name: String
    /// Base address with a trailing slash, e.g. `https://bambuddy.example.com/`.
    var url: URL

    init(id: UUID = UUID(), name: String, url: URL) {
        self.id = id
        self.name = name
        self.url = url
    }

    /// Stable, URL-safe key for this server (relay webhook path, Live Activity row ids).
    var key: String { id.uuidString.lowercased() }

    /// A name for a server the user hasn't named yet: its host.
    static func defaultName(for url: URL) -> String { url.host() ?? url.absoluteString }
}

/// Where API keys live. The app and its extensions use the shared keychain; tests use memory.
protocol APIKeyStore {
    func key(account: String) -> String?
    func setKey(_ key: String?, account: String)
    /// The single-server app's one key (stored without an account).
    func legacyKey() -> String?
    func removeLegacyKey()
}

/// Every server the app knows, the active one, and each server's API key and webhook state.
///
/// Profiles are a JSON list in App Group defaults (so the notification extension and widgets
/// can read them). Each server's API key is its own item in the shared keychain: the same
/// service and access group the single-server app used, with the profile id as the account.
struct ServerStore {
    let defaults: UserDefaults
    let keys: APIKeyStore

    static let profilesKey = "servers"
    static let activeKey = "activeServerID"
    static let webhooksKey = "webhookInstalledForServer"
    static let legacyHookKey = "legacyWebhookServerID"
    static let relayAdoptKey = "relayAdoptServerID"
    // Single-server settings that the migration reads.
    static let legacyURLKey = "serverURL"
    static let legacyWebhookKey = "webhookInstalledFor"

    /// The real store (App Group defaults, shared keychain).
    static var current: ServerStore {
        ServerStore(defaults: ServerConfig.defaults, keys: KeychainAPIKeyStore(service: ServerConfig.keychainService,
                                                                                 accessGroup: ServerConfig.accessGroup))
    }

    // MARK: Profiles

    var profiles: [ServerProfile] {
        get {
            if let data = defaults.data(forKey: Self.profilesKey),
               let list = try? JSONDecoder().decode([ServerProfile].self, from: data) {
                return list
            }
            #if DEBUG
                // Simulator testing: `-serverURL <url> -apiKey bb_...` launch arguments.
                if let launch = UserDefaults.standard.string(forKey: Self.legacyURLKey).flatMap(URL.init(string:)) {
                    return [ServerProfile(id: Self.launchArgumentID, name: ServerProfile.defaultName(for: launch), url: launch)]
                }
            #endif
            return []
        }
        nonmutating set {
            defaults.set(try? JSONEncoder().encode(newValue), forKey: Self.profilesKey)
        }
    }

    var activeID: UUID? {
        get { defaults.string(forKey: Self.activeKey).flatMap(UUID.init(uuidString:)) }
        nonmutating set { defaults.set(newValue?.uuidString, forKey: Self.activeKey) }
    }

    /// The server the per-server screens (queue, inventory, library, admin, ...) work on.
    var active: ServerProfile? {
        let list = profiles
        return list.first { $0.id == activeID } ?? list.first
    }

    func profile(_ id: UUID) -> ServerProfile? { profiles.first { $0.id == id } }

    func profile(key: String) -> ServerProfile? { profiles.first { $0.key == key.lowercased() } }

    /// The profile whose address `url` starts with (same scheme, host, port and base path).
    func profile(matching url: URL) -> ServerProfile? {
        let target = url.absoluteString.lowercased()
        return profiles
            .filter { target.hasPrefix($0.url.absoluteString.lowercased()) }
            .max { $0.url.absoluteString.count < $1.url.absoluteString.count }
    }

    // MARK: API keys

    func apiKey(for id: UUID) -> String? {
        if let key = keys.key(account: id.uuidString) { return key }
        #if DEBUG
            if id == Self.launchArgumentID { return UserDefaults.standard.string(forKey: "apiKey") }
        #endif
        return nil
    }

    func setAPIKey(_ key: String?, for id: UUID) {
        let trimmed = key?.trimmingCharacters(in: .whitespacesAndNewlines)
        keys.setKey(trimmed?.isEmpty == false ? trimmed : nil, account: id.uuidString)
    }

    /// Adds `profile`'s API key, if it has one, to a request bound for that server.
    func authorize(_ request: inout URLRequest, for profile: ServerProfile) {
        if let key = apiKey(for: profile.id) { request.setValue(key, forHTTPHeaderField: "X-API-Key") }
    }

    // MARK: Webhook install state

    /// The server address this phone's webhook was last installed into, per profile
    /// (so changing a server's address asks for setup again).
    func webhookInstalledFor(_ id: UUID) -> String? {
        (defaults.dictionary(forKey: Self.webhooksKey) as? [String: String])?[id.uuidString]
    }

    func setWebhookInstalledFor(_ value: String?, for id: UUID) {
        var all = (defaults.dictionary(forKey: Self.webhooksKey) as? [String: String]) ?? [:]
        all[id.uuidString] = value
        defaults.set(all, forKey: Self.webhooksKey)
    }

    func webhookInstalled(for profile: ServerProfile) -> Bool {
        webhookInstalledFor(profile.id) == profile.url.absoluteString
    }

    /// The server whose webhook was installed by the single-server app, at the relay URL with no
    /// server in it. The relay is told so it can file those events under this server.
    var legacyWebhookServerID: UUID? {
        get { defaults.string(forKey: Self.legacyHookKey).flatMap(UUID.init(uuidString:)) }
        nonmutating set { defaults.set(newValue?.uuidString, forKey: Self.legacyHookKey) }
    }

    /// The server that the relay's entry from before servers had keys belongs to (the one migrated from the
    /// single-server app, or the one an older relay was given), until the relay has filed the entry, its
    /// printers and its key-less webhook under it.
    var relayAdoptionServerID: UUID? {
        get { defaults.string(forKey: Self.relayAdoptKey).flatMap(UUID.init(uuidString:)) }
        nonmutating set { defaults.set(newValue?.uuidString, forKey: Self.relayAdoptKey) }
    }

    // MARK: Changes

    @discardableResult
    func add(name: String, url: URL) -> ServerProfile {
        let profile = ServerProfile(name: name, url: url)
        profiles = profiles + [profile]
        if activeID == nil { activeID = profile.id }
        return profile
    }

    func update(_ profile: ServerProfile) {
        profiles = profiles.map { $0.id == profile.id ? profile : $0 }
    }

    func remove(_ id: UUID) {
        let remaining = profiles.filter { $0.id != id }
        profiles = remaining
        setAPIKey(nil, for: id)
        setWebhookInstalledFor(nil, for: id)
        if legacyWebhookServerID == id { legacyWebhookServerID = nil }
        if relayAdoptionServerID == id { relayAdoptionServerID = nil }
        if activeID == id { activeID = remaining.first?.id }
    }

    func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        var list = profiles
        let moving = source.sorted().map { list[$0] }
        for index in source.sorted(by: >) { list.remove(at: index) }
        let insertAt = destination - source.filter { $0 < destination }.count
        list.insert(contentsOf: moving, at: max(0, min(insertAt, list.count)))
        profiles = list
    }

    // MARK: Migration from the single-server app

    /// Turns the single-server settings (address, API key, webhook state) into the first profile,
    /// once. An existing install keeps working without signing in again. Returns the new profile.
    @discardableResult
    func migrateIfNeeded() -> ServerProfile? {
        guard defaults.data(forKey: Self.profilesKey) == nil,
              let legacyURL = defaults.string(forKey: Self.legacyURLKey).flatMap(URL.init(string:)) else { return nil }
        let profile = ServerProfile(name: ServerProfile.defaultName(for: legacyURL), url: legacyURL)
        let legacyKey = keys.legacyKey()
        if let legacyKey {
            keys.setKey(legacyKey, account: profile.id.uuidString)
            // Keep the old item unless the copy reads back; then the next launch tries again.
            guard keys.key(account: profile.id.uuidString) == legacyKey else { return nil }
        }
        if let installed = defaults.string(forKey: Self.legacyWebhookKey), installed == legacyURL.absoluteString {
            setWebhookInstalledFor(installed, for: profile.id)
            legacyWebhookServerID = profile.id
        }
        profiles = [profile]
        activeID = profile.id
        relayAdoptionServerID = profile.id
        if legacyKey != nil { keys.removeLegacyKey() }
        defaults.removeObject(forKey: Self.legacyURLKey)
        defaults.removeObject(forKey: Self.legacyWebhookKey)
        return profile
    }

    #if DEBUG
        static let launchArgumentID = UUID(uuidString: "00000000-0000-0000-0000-00000000000A")!
    #endif
}

/// API keys in the shared keychain: one generic-password item per server, account = profile id.
/// The single-server app stored its one key under the same service with no account.
struct KeychainAPIKeyStore: APIKeyStore {
    let service: String
    let accessGroup: String?

    func query(account: String?) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
        ]
        if let account { query[kSecAttrAccount as String] = account }
        if let accessGroup { query[kSecAttrAccessGroup as String] = accessGroup }
        return query
    }

    /// Every item under the service whose account isn't a profile id (the old single key).
    private func legacyItems() -> [[String: Any]] {
        var query = query(account: nil)
        query[kSecReturnAttributes as String] = true
        query[kSecReturnData as String] = true
        query[kSecReturnPersistentRef as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitAll
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let items = result as? [[String: Any]] else { return [] }
        return items.filter { item in
            let account = item[kSecAttrAccount as String] as? String ?? ""
            return UUID(uuidString: account) == nil
        }
    }

    func legacyKey() -> String? {
        legacyItems().lazy.compactMap { ($0[kSecValueData as String] as? Data).flatMap { String(data: $0, encoding: .utf8) } }.first
    }

    func removeLegacyKey() {
        for item in legacyItems() {
            guard let ref = item[kSecValuePersistentRef as String] else { continue }
            SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecValuePersistentRef as String: ref] as CFDictionary)
        }
    }

    func key(account: String) -> String? {
        var query = query(account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func setKey(_ key: String?, account: String) {
        SecItemDelete(query(account: account) as CFDictionary)
        guard let key, !key.isEmpty else { return }
        var query = query(account: account)
        query[kSecValueData as String] = Data(key.utf8)
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(query as CFDictionary, nil)
    }
}

/// Short-lived media tokens (camera snapshots, photos, thumbnails), cached per server.
actor MediaTokenCache {
    static let shared = MediaTokenCache()
    private var tokens: [UUID: (value: String, expires: Date)] = [:]

    /// Server tokens last 60 minutes; reuse for 50.
    func token(for profile: ServerProfile, store: ServerStore = .current) async -> String? {
        if let cached = tokens[profile.id], cached.expires > Date() { return cached.value }
        var request = URLRequest(url: profile.url.appending(path: "api/v1/printers/camera/stream-token"))
        request.httpMethod = "POST"
        store.authorize(&request, for: profile)
        guard let result = try? await URLSession.shared.data(for: request),
              (result.1 as? HTTPURLResponse)?.statusCode == 200,
              let body = try? JSONDecoder().decode([String: String].self, from: result.0),
              let token = body["token"] else { return nil }
        tokens[profile.id] = (token, Date().addingTimeInterval(50 * 60))
        return token
    }

    func forget(_ id: UUID) { tokens[id] = nil }
}
