import Foundation

/// The relay requests about which servers it checks for this phone.
protocol RelayServerRequests {
    func setPollCredentials(for profile: ServerProfile, apiKey: String) async throws
    func adoptOriginalServer(as profile: ServerProfile) async throws
    func removePollCredentials(serverKey: String) async throws
}

extension RelayClient: RelayServerRequests {}

/// Keeps the servers the relay checks in step with the app's, also with a relay from before a phone could
/// have more than one.
///
/// That older relay holds one entry per phone. It ignores `server_key`, and any request without a server
/// address clears the entry, whichever server was meant. So it isn't asked to adopt a server, and is asked to
/// remove one only if the entry is that server's. `ServerStore.relayAdoptionServerID` says whose entry it is
/// until the relay has been updated and can file it under that server.
struct RelayServerSync {
    let store: ServerStore
    let relay: RelayServerRequests
    /// `polled_servers` from the last registration: nil from an older relay, or before the first answer.
    let polled: [String]?

    /// Once: has the relay file the entry it holds from before servers had keys (its credentials, printers and
    /// key-less webhook) under the server it belongs to. Waits for a relay that can, and for one that can be
    /// reached. Returns that server.
    func adoptOriginalServer() async -> UUID? {
        guard polled != nil, let id = store.relayAdoptionServerID else { return nil }
        guard let profile = store.profile(id) else { store.relayAdoptionServerID = nil; return nil }
        do {
            try await relay.adoptOriginalServer(as: profile)
            store.relayAdoptionServerID = nil
        } catch APIError.http(let code, _) where code != 0 {
            // The relay answered (for example without polling set up): nothing to retry.
            store.relayAdoptionServerID = nil
        } catch {}
        return id
    }

    /// Whether the relay can check this server: an older relay's one entry stays with the server it belongs to.
    func canCheck(_ profile: ServerProfile) -> Bool {
        polled != nil || store.relayAdoptionServerID == nil || store.relayAdoptionServerID == profile.id
    }

    /// Hands over a server's read-only key.
    @discardableResult
    func setPollCredentials(for profile: ServerProfile, apiKey: String) async -> Bool {
        guard canCheck(profile),
              (try? await relay.setPollCredentials(for: profile, apiKey: apiKey)) != nil else { return false }
        if polled == nil { store.relayAdoptionServerID = profile.id }
        return true
    }

    /// Stops the relay checking a server that is being removed from the app.
    func remove(_ profile: ServerProfile) async {
        guard polled != nil || store.relayAdoptionServerID == profile.id else { return }
        try? await relay.removePollCredentials(serverKey: profile.key)
    }

    /// Stops the relay checking servers that were removed from the app while it couldn't be told.
    func removeForgottenServers() async {
        let known = Set(store.profiles.map(\.key))
        for key in polled ?? [] where !key.isEmpty && !known.contains(key) {
            try? await relay.removePollCredentials(serverKey: key)
        }
    }
}
