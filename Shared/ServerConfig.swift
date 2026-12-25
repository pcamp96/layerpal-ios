import Foundation

/// Everything the app and its extensions share: the Bambuddy servers (see `ServerStore`),
/// App Group defaults, and this phone's LayerPal relay registration.
///
/// `serverURL`, `apiKey` and `authorize` follow the active server, so code written for one
/// server keeps working; anything tied to a particular printer passes its own `ServerProfile`.
enum ServerConfig {
    private static let relayTokenKey = "relayToken"
    private static let webhookURLKey = "webhookURL"
    static var keychainService: String { "\(bundleBase).apikey" }

    private static func info(_ key: String) -> String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String,
              !value.isEmpty, !value.hasPrefix("$(") else { return nil }
        return value
    }

    /// The app's base bundle ID (LAYERPAL_BUNDLE_ID); keychain names and the shared group derive from it.
    static var bundleBase: String {
        info("BundleBase") ?? (Bundle.main.bundleIdentifier ?? "layerpal").replacingOccurrences(of: ".widgets", with: "")
            .replacingOccurrences(of: ".notificationservice", with: "")
    }

    private static var appGroup: String { info("AppGroup") ?? "group.\(bundleBase)" }

    static var accessGroup: String? {
        info("AppIdentifierPrefix").map { "\($0)\(bundleBase).shared" }
    }

    static var defaults: UserDefaults { UserDefaults(suiteName: appGroup) ?? .standard }

    // MARK: Active Bambuddy server

    /// The active server's address.
    static var serverURL: URL? { ServerStore.current.active?.url }

    /// The active server's API key.
    static var apiKey: String? { ServerStore.current.active.flatMap { ServerStore.current.apiKey(for: $0.id) } }

    /// Adds the active server's auth to a request to that server.
    static func authorize(_ request: inout URLRequest) {
        guard let active = ServerStore.current.active else { return }
        ServerStore.current.authorize(&request, for: active)
    }

    // MARK: LayerPal relay

    /// nil when the build has no relay configured (RELAY_URL empty): no push or Live Activity updates.
    static var relayURL: URL? {
        info("RelayURL").flatMap(URL.init(string:))
    }

    /// Secret that identifies this phone to the relay (also part of its webhook URLs).
    static var relayToken: String? {
        get { defaults.string(forKey: relayTokenKey) }
        set { defaults.set(newValue, forKey: relayTokenKey) }
    }

    /// The relay's webhook URL for this phone. Each server gets its own path under it (`webhookURL(for:)`).
    static var webhookURL: URL? {
        get { defaults.string(forKey: webhookURLKey).flatMap(URL.init(string:)) }
        set { defaults.set(newValue?.absoluteString, forKey: webhookURLKey) }
    }

    /// The URL a particular server posts its events to, so the relay knows which server sent them.
    static func webhookURL(for profile: ServerProfile) -> URL? {
        webhookURL?.appending(path: profile.key)
    }

    // MARK: Media tokens

    /// Short-lived token that the active server's camera snapshot / photo / thumbnail URLs need.
    static func streamToken() async -> String? {
        guard let active = ServerStore.current.active else { return nil }
        return await MediaTokenCache.shared.token(for: active)
    }
}
