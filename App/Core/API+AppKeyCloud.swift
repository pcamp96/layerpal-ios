import Foundation

/// Bambuddy shares an account's Bambu Cloud sign-in only with API keys that have cloud access
/// (`can_access_cloud`, off by default). A key without it is told "no Bambu Cloud token" by
/// /makerworld/status and /slicer/presets even when the account is signed in, so those screens
/// check the key before saying the server has no sign-in.
extension APIClient {
    /// Whether this app's key may use the account's Bambu Cloud sign-in. Every /cloud/* route refuses
    /// a key without cloud access with a 403, before it looks for a sign-in at all. nil for any other
    /// answer (no key, an older server, the network).
    func appKeyCanUseCloud() async -> Bool? {
        do {
            _ = try await request("cloud/status")
            return true
        } catch APIError.http(403, _) {
            return false
        } catch {
            return nil
        }
    }

    /// Turns on cloud access for this app's own key on its server (PATCH /api-keys/{id}, an admin
    /// session). The key list only shows each key's first 8 characters, so that is how the app's
    /// key is found.
    func allowCloudForAppKey(bearer: String?) async throws {
        guard let server, let key = ServerStore.current.apiKey(for: server.id), key.count >= 8 else {
            throw AdminError.message("This app has no key for \(server?.name ?? "this server"). Remove the server and add it again.")
        }
        let prefix = String(key.prefix(8))
        let mine = try await adminAPIKeys(bearer: bearer).filter { $0.keyPrefix.hasPrefix(prefix) }
        guard mine.count == 1, let own = mine.first else {
            throw AdminError.message("Couldn't find this app's key on \(server.name). Remove the server and add it again to get a new key.")
        }
        guard !own.canAccessCloud else { return }
        _ = try await request("api-keys/\(own.id)", method: "PATCH",
                              body: AdminJSON.object(["can_access_cloud": .bool(true)]), bearer: bearer)
    }
}
