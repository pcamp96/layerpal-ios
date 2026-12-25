import Combine
import SwiftUI

/// A printer on one particular server. Bambuddy's printer ids are only unique within a
/// server, so merged state is never keyed by the bare id.
struct PrinterRef: Hashable, Codable, Sendable {
    let serverID: UUID
    let printerID: Int
}

/// The farm across every server: one `FarmStore` (with its own WebSocket, permissions and
/// login state) per server, and the merged lists the farm screen shows.
@MainActor
final class FarmHub: ObservableObject {
    static let shared = FarmHub()

    /// One store per server, in the user's server order.
    @Published private(set) var stores: [FarmStore] = []

    /// Stands in when no server is set up yet.
    private let empty = FarmStore(server: nil)
    private var forwarders: [UUID: AnyCancellable] = [:]
    private var running = false

    init() { sync() }

    /// A printer as the merged farm lists it.
    struct Item: Identifiable, Hashable {
        let server: ServerProfile
        let printer: Printer
        var id: PrinterRef { PrinterRef(serverID: server.id, printerID: printer.id) }
    }

    // MARK: Stores

    var isMultiServer: Bool { stores.count > 1 }

    /// The store the per-server screens use.
    var activeStore: FarmStore { store(ServerStore.current.active?.id) ?? stores.first ?? empty }

    func store(_ serverID: UUID?) -> FarmStore? {
        guard let serverID else { return nil }
        return stores.first { $0.serverID == serverID }
    }

    /// Brings the stores in line with the saved servers: new servers connect, removed ones
    /// disconnect, a changed address reconnects.
    func sync() {
        let profiles = ServerStore.current.profiles
        var next: [FarmStore] = []
        for profile in profiles {
            if let existing = store(profile.id) {
                existing.update(server: profile)
                next.append(existing)
            } else {
                let store = FarmStore(server: profile)
                forwarders[profile.id] = store.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
                if running { store.start() }
                next.append(store)
            }
        }
        for gone in stores where !profiles.contains(where: { $0.id == gone.serverID }) {
            gone.stop()
            if let id = gone.serverID { forwarders[id] = nil }
        }
        stores = next
        liveActivityChanged()
    }

    func start() {
        running = true
        for store in stores { store.start() }
    }

    func stop() {
        running = false
        for store in stores { store.stop() }
    }

    /// Reconnects every server (after a sign-in or a changed key).
    func reconnectAll() {
        sync()
        running = true
        for store in stores { store.restart() }
    }

    func refresh() async {
        await withTaskGroup(of: Void.self) { group in
            for store in stores { group.addTask { await store.refresh() } }
        }
    }

    // MARK: Merged farm

    /// Active printers on every server, server by server.
    var items: [Item] {
        stores.flatMap { store in
            store.server.map { server in store.activePrinters.map { Item(server: server, printer: $0) } } ?? []
        }
    }

    func store(for ref: PrinterRef) -> FarmStore? { store(ref.serverID) }

    func status(_ ref: PrinterRef) -> PrinterStatus? { store(ref.serverID)?.statuses[ref.printerID] }

    func state(_ ref: PrinterRef) -> FarmState { store(ref.serverID)?.state(ref.printerID) ?? FarmState(nil) }

    func count(_ state: FarmState) -> Int { stores.reduce(0) { $0 + $1.count(state) } }

    /// Printers that need a person, on any server.
    var needsAttention: [Item] {
        stores.flatMap { store in
            store.server.map { server in store.needsAttention.map { Item(server: server, printer: $0) } } ?? []
        }
    }

    var needsAttentionCount: Int { stores.reduce(0) { $0 + $1.needsAttention.count } }

    /// Soonest-finishing active print on any server.
    var soonestRemaining: Int? {
        stores.compactMap { store in
            store.printingSoonestFirst.first.flatMap { store.statuses[$0.id]?.remainingTime }
        }.filter { $0 > 0 }.min()
    }

    /// Every location name across servers (a location is just a label, so equal names merge).
    var locations: [String] {
        Array(Set(stores.flatMap(\.locations))).sorted {
            $0.isEmpty ? false : ($1.isEmpty ? true : $0.localizedStandardCompare($1) == .orderedAscending)
        }
    }

    /// Finds a printer by name, preferring `serverKey`'s server, then the active one (notification taps).
    func find(name: String, serverKey: String?) -> Item? {
        Self.pick(items.filter { $0.printer.name == name }, serverKey: serverKey, activeID: ServerStore.current.active?.id)
    }

    /// Among printers with the same name: the sending server's, else the active server's, else the first.
    nonisolated static func pick(_ matches: [Item], serverKey: String?, activeID: UUID?) -> Item? {
        if let serverKey, let exact = matches.first(where: { $0.server.key == serverKey.lowercased() }) { return exact }
        return matches.first { $0.server.id == activeID } ?? matches.first
    }

    // MARK: Live Activity

    /// A store has new statuses: rebuild the one card from every server.
    func liveActivityChanged() {
        let labelled = isMultiServer
        let statuses = stores.flatMap { store -> [(printer: Printer, server: String?, status: PrinterStatus)] in
            store.activePrinters.compactMap { printer in
                store.statuses[printer.id].map { (printer, labelled ? store.server?.key : nil, $0) }
            }
        }
        PushManager.shared.syncLiveActivity(statuses)
    }
}

// MARK: - Printer scope

extension View {
    /// Puts a printer's views on its own server: its store (permissions, statuses), its API client
    /// and its profile, whichever server is active.
    func printerScope(_ store: FarmStore) -> some View {
        environmentObject(store)
            .environment(\.api, store.api)
            .environment(\.server, store.server)
    }
}

private struct ServerProfileKey: EnvironmentKey {
    static let defaultValue: ServerProfile? = nil
}

extension EnvironmentValues {
    /// The server the surrounding printer views belong to (nil outside a printer scope).
    var server: ServerProfile? {
        get { self[ServerProfileKey.self] }
        set { self[ServerProfileKey.self] = newValue }
    }
}
