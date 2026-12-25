import Foundation
import SwiftUI

/// Live state of one server's printers (`FarmHub` holds one per server).
///
/// One WebSocket (`/api/v1/ws`) carries every printer's status. Messages are
/// partial status objects, so each is merged key by key into a raw dictionary
/// per printer, decoded off the main thread, and published in batches at most
/// twice a second so an 80-printer farm doesn't thrash SwiftUI. If the socket
/// can't stay up, it falls back to `GET /bulk/printer-statuses` polling.
@MainActor
final class FarmStore: ObservableObject {
    /// The active server's store, for the per-server screens.
    static var shared: FarmStore { FarmHub.shared.activeStore }

    /// nil only for the stand-in store before any server is set up.
    private(set) var server: ServerProfile?
    var serverID: UUID? { server?.id }
    /// Talks to this store's own server, whichever server is active.
    var api: APIClient { APIClient(server: server) }

    init(server: ServerProfile?) {
        self.server = server
    }

    /// A renamed server keeps its connection; a new address reconnects.
    func update(server profile: ServerProfile) {
        let moved = profile.url != server?.url
        server = profile
        if moved, running { restart() }
    }

    enum Connection: Equatable {
        case connecting, live, polling, offline(String)
        /// Older than the oldest Bambuddy LayerPal supports.
        case needsUpdate(version: String)
        /// The server turned LayerPal's key down (revoked, or the account lost access).
        case rejected

        /// Nothing to show from this server until the user fixes something.
        var isBlocked: Bool {
            switch self {
            case .needsUpdate, .rejected: true
            default: false
            }
        }
    }

    @Published private(set) var printers: [Printer] = []
    @Published private(set) var statuses: [Int: PrinterStatus] = [:]
    @Published private(set) var permissions: Set<String> = []
    @Published private(set) var authEnabled = true
    /// The server's Bambuddy version, once it has answered.
    @Published private(set) var serverVersion: String?
    @Published private(set) var connection: Connection = .connecting
    @Published private(set) var lastUpdated: Date?

    private let merger = StatusMerger()
    private var socketTask: Task<Void, Never>?
    private var flushTask: Task<Void, Never>?
    private var pollTask: Task<Void, Never>?
    private var running = false
    private var versionCheckedAt: Date?

    // MARK: Permissions

    func can(_ permission: String) -> Bool { !authEnabled || permissions.contains(permission) }
    var canControl: Bool { can("printers:control") }
    var canQueue: Bool { can("queue:create") }

    func canControl(_ printerId: Int) -> Bool { canControl && (statuses[printerId]?.acceptsControl ?? false) }

    // MARK: Derived views

    var activePrinters: [Printer] { printers.filter { $0.isActive != false } }

    func state(_ id: Int) -> FarmState { FarmState(statuses[id]) }

    func count(_ state: FarmState) -> Int { activePrinters.filter { self.state($0.id) == state }.count }

    /// Printers that need a person: errors, paused, finished/awaiting plate clear.
    var needsAttention: [Printer] {
        activePrinters.filter { p in
            let s = state(p.id)
            return s == .error || s == .paused || statuses[p.id]?.awaitingPlateClear == true
        }
    }

    /// Soonest-finishing active prints first.
    var printingSoonestFirst: [Printer] {
        activePrinters.filter { statuses[$0.id]?.isPrinting == true }.sorted {
            (statuses[$0.id]?.remainingTime ?? .max) < (statuses[$1.id]?.remainingTime ?? .max)
        }
    }

    var locations: [String] {
        Array(Set(activePrinters.map { $0.location?.isEmpty == false ? $0.location! : "" })).sorted {
            $0.isEmpty ? false : ($1.isEmpty ? true : $0.localizedStandardCompare($1) == .orderedAscending)
        }
    }

    // MARK: Lifecycle

    func start() {
        guard !running, server != nil else { return }
        running = true
        flushTask = Task { [weak self] in await self?.flushLoop() }
        Task { await refresh() }
    }

    /// Opens the live connection once the server has answered a refresh.
    private func ensureSocket() {
        guard running, socketTask == nil, !connection.isBlocked else { return }
        socketTask = Task { [weak self] in await self?.socketLoop() }
    }

    func stop() {
        running = false
        socketTask?.cancel()
        flushTask?.cancel()
        pollTask?.cancel()
        socketTask = nil
        flushTask = nil
        pollTask = nil
    }

    func restart() {
        stop()
        printers = []
        statuses = [:]
        permissions = []
        connection = .connecting
        versionCheckedAt = nil
        Task { await merger.reset() }
        start()
    }

    /// Full REST refresh: printer list, permissions, and every status in one bulk call.
    func refresh() async {
        guard let server = server?.url else { return }
        let api = self.api
        // Recheck the version now and then (an update can happen while the app is open).
        if versionCheckedAt.map({ Date().timeIntervalSince($0) > 600 }) ?? true || connection.isBlocked {
            if let version = try? await api.publicServerVersion() {
                versionCheckedAt = Date()
                serverVersion = version
                if ServerVersion.isTooOld(version) {
                    connection = .needsUpdate(version: version)
                    printers = []
                    statuses = [:]
                    socketTask?.cancel()
                    socketTask = nil
                    return
                }
            }
        }
        do {
            authEnabled = (try? await api.authStatus(server: server).authEnabled) ?? true
            let list = try await api.printers()
            printers = list
            if authEnabled, let me = try? await api.me() {
                permissions = Set(me.permissions ?? [])
            }
            let ids = list.filter { $0.isActive != false }.map(\.id)
            if !ids.isEmpty {
                let data = try await api.bulkStatusData(ids: ids)
                await merger.ingestBulk(data)
                await flush()
            }
            switch connection {
            case .offline: connection = .polling
            case .needsUpdate, .rejected: connection = .connecting
            default: break
            }
            ensureSocket()
        } catch let APIError.http(code, _) where code == 401 || code == 403 {
            connection = .rejected
            socketTask?.cancel()
            socketTask = nil
        } catch {
            connection = .offline(error.localizedDescription)
            ensureSocket() // keeps retrying, and falls back to polling
        }
    }

    // MARK: WebSocket

    private func socketLoop() async {
        var backoff: UInt64 = 2
        while !Task.isCancelled {
            // An unreachable server stays reported as offline until it answers again.
            if case .offline = connection {} else { connection = .connecting }
            do {
                try await runSocket()
                backoff = 2
            } catch {
                if Task.isCancelled { return }
                startPolling()
                try? await Task.sleep(nanoseconds: backoff * 1_000_000_000)
                backoff = min(backoff * 2, 60)
            }
        }
    }

    private func runSocket() async throws {
        guard let base = server?.url,
              var components = URLComponents(url: base.appending(path: "api/v1/ws"), resolvingAgainstBaseURL: false)
        else { throw APIError.notConfigured }
        components.scheme = components.scheme == "http" ? "ws" : "wss"
        if authEnabled { components.queryItems = [URLQueryItem(name: "token", value: try await api.wsToken())] }
        guard let url = components.url else { throw APIError.notConfigured }

        let task = URLSession.shared.webSocketTask(with: url)
        task.resume()
        defer { task.cancel(with: .goingAway, reason: nil) }

        let pinger = Task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                try? await task.send(.string(#"{"type":"ping"}"#))
            }
        }
        defer { pinger.cancel() }

        var announcedLive = false
        while !Task.isCancelled {
            let message = try await task.receive()
            if !announcedLive {
                announcedLive = true
                connection = .live
                pollTask?.cancel()
                pollTask = nil
            }
            let data: Data
            switch message {
            case let .string(text): data = Data(text.utf8)
            case let .data(d): data = d
            @unknown default: continue
            }
            let needsRefresh = await merger.ingestMessage(data)
            if needsRefresh { Task { await refresh() } }
        }
    }

    private func startPolling() {
        guard pollTask == nil else { return }
        if case .offline = connection {} else { connection = .polling }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                // A server that needs the user (update, sign in) is checked less often.
                let blocked = self?.connection.isBlocked ?? false
                try? await Task.sleep(nanoseconds: (blocked ? 120 : 15) * 1_000_000_000)
            }
        }
    }

    // MARK: Batching

    private func flushLoop() async {
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 500_000_000)
            await flush()
        }
    }

    private func flush() async {
        let changed = await merger.drain()
        guard !changed.isEmpty else { return }
        for (id, status) in changed { statuses[id] = status }
        lastUpdated = Date()
        FarmHub.shared.liveActivityChanged()
    }
}

/// Merges partial status dictionaries and decodes them off the main actor.
actor StatusMerger {
    private var raw: [Int: [String: Any]] = [:]
    private var dirty = Set<Int>()
    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }()

    func reset() {
        raw = [:]
        dirty = []
    }

    func ingestBulk(_ data: Data) {
        guard let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return }
        for item in list {
            guard let id = item["id"] as? Int else { continue }
            raw[id, default: [:]].merge(item) { _, new in new }
            dirty.insert(id)
        }
    }

    /// Returns true when the message means the printer list itself changed.
    func ingestMessage(_ data: Data) -> Bool {
        guard let msg = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = msg["type"] as? String else { return false }
        switch type {
        case "printer_status":
            guard let id = msg["printer_id"] as? Int, let payload = msg["data"] as? [String: Any] else { return false }
            raw[id, default: [:]].merge(payload) { _, new in new }
            dirty.insert(id)
            return false
        case "printer_locations_changed":
            return true
        default:
            return false
        }
    }

    func drain() -> [Int: PrinterStatus] {
        var out: [Int: PrinterStatus] = [:]
        for id in dirty {
            guard let dict = raw[id], let data = try? JSONSerialization.data(withJSONObject: dict),
                  let status = try? decoder.decode(PrinterStatus.self, from: data) else { continue }
            out[id] = status
        }
        dirty.removeAll()
        return out
    }
}

/// The oldest Bambuddy release LayerPal works with.
enum ServerVersion {
    static let minimum = [1, 3, 0]

    /// Leading numeric parts of a version: "1.4.1b1" → [1, 4, 1], "1.2.5.7" → [1, 2, 5, 7].
    static func components(_ version: String) -> [Int] {
        var parts: [Int] = []
        for piece in version.trimmingCharacters(in: .whitespaces).drop(while: { $0 == "v" }).split(separator: ".") {
            let digits = piece.prefix { $0.isNumber }
            guard let number = Int(digits) else { break }
            parts.append(number)
            if digits.count < piece.count { break } // "1b1": stop after the number
        }
        return parts
    }

    static func isTooOld(_ version: String) -> Bool {
        let parts = components(version)
        guard !parts.isEmpty else { return false } // unknown format: let the server decide
        for (index, needed) in minimum.enumerated() {
            let have = index < parts.count ? parts[index] : 0
            if have != needed { return have < needed }
        }
        return false
    }
}
