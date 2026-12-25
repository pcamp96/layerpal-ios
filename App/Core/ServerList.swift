import SwiftUI

/// The Bambuddy servers this phone is connected to, for SwiftUI. Writes go through to
/// `ServerStore` (App Group defaults and the shared keychain).
///
/// The active server is the one the per-server screens use: queue, inventory, library,
/// projects, archives, profiles, maintenance, finance, admin, server ops and stats.
@MainActor
final class ServerList: ObservableObject {
    static let shared = ServerList()

    @Published private(set) var servers: [ServerProfile] = []
    @Published private(set) var activeID: UUID?

    private let store: ServerStore

    init(store: ServerStore = .current) {
        self.store = store
        reload()
    }

    var active: ServerProfile? { servers.first { $0.id == activeID } ?? servers.first }

    /// More than one server: screens label which server they show.
    var isMultiServer: Bool { servers.count > 1 }

    func server(_ id: UUID) -> ServerProfile? { servers.first { $0.id == id } }

    func reload() {
        servers = store.profiles
        activeID = store.active?.id
    }

    @discardableResult
    func add(name: String, url: URL) -> ServerProfile {
        let profile = store.add(name: name, url: url)
        reload()
        return profile
    }

    func update(_ profile: ServerProfile) {
        store.update(profile)
        reload()
    }

    func rename(_ id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var profile = server(id), !trimmed.isEmpty, trimmed != profile.name else { return }
        profile.name = String(trimmed.prefix(40))
        update(profile)
    }

    func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        store.move(fromOffsets: source, toOffset: destination)
        reload()
    }

    /// Moves one server up (-1) or down (+1). The farm and every server list follow this order.
    func move(_ id: UUID, by offset: Int) {
        guard let index = servers.firstIndex(where: { $0.id == id }), servers.indices.contains(index + offset) else { return }
        move(fromOffsets: IndexSet(integer: index), toOffset: offset > 0 ? index + offset + 1 : index + offset)
    }

    func remove(_ id: UUID) {
        store.remove(id)
        Task { await MediaTokenCache.shared.forget(id) }
        reload()
    }

    func setActive(_ id: UUID) {
        guard server(id) != nil, id != activeID else { return }
        store.activeID = id
        reload()
    }
}
