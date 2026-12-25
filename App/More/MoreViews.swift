import SwiftUI

/// iPhone (compact width) More tab: the servers first, then every other screen. On iPad the same items
/// live in the sidebar.
struct MoreView: View {
    @EnvironmentObject private var farm: FarmStore
    @EnvironmentObject private var servers: ServerList
    @ObservedObject private var admin = AdminSession.shared
    @ObservedObject private var badges = MoreBadges.shared
    @State private var path: [MoreRoute] = []

    /// What the More stack can show.
    enum MoreRoute: Hashable {
        case item(MoreItem)
        case server(UUID)
        case addServer

        /// The switcher bar shows under screens that show the selected server only.
        var followsSelectedServer: Bool {
            if case let .item(item) = self { return item.followsSelectedServer }
            return false
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    ForEach(servers.servers) { server in
                        NavigationLink(value: MoreRoute.server(server.id)) { ServerStatusRow(server: server) }
                    }
                    .onMove { servers.move(fromOffsets: $0, toOffset: $1) }
                    NavigationLink(value: MoreRoute.addServer) {
                        Label("Add a server", systemImage: "plus.circle").foregroundStyle(Color.accentTeal)
                    }
                } header: {
                    ServersHeader()
                }
                ForEach(MoreItem.Group.allCases, id: \.self) { group in
                    Section {
                        if group == .admin { AdminSessionRow() }
                        ForEach(MoreItem.visible(in: group, farm: farm, admin: admin)) { item in
                            NavigationLink(value: MoreRoute.item(item)) { MoreItemLabel(item: item) }
                        }
                        if group == .app, let url = ServerConfig.serverURL {
                            OpenBambuddyLink(url: url)
                        }
                    } header: {
                        Text(group.rawValue)
                    }
                }
            }
            .farmBackground()
            .navigationTitle("More")
            .navigationDestination(for: MoreRoute.self) { route in
                switch route {
                case let .item(item): item.destination(farm: farm)
                case let .server(id): ServerDetailView(serverID: id, onChanged: { FarmHub.shared.reconnectAll() })
                case .addServer:
                    ServerConnectScreen(existing: nil) { profile in
                        // Straight to the new server's page.
                        path = [.server(profile.id)]
                        FarmHub.shared.reconnectAll()
                    }
                }
            }
            .task {
                await admin.refreshStatus()
                await badges.load()
            }
        }
        // A server switch rebuilds the stack: the open section stays, screens pushed inside it close, since
        // they belong to the previous server.
        .id(servers.activeID)
        .serverSwitcherBar(path.last?.followsSelectedServer ?? true)
    }
}

struct OpenBambuddyLink: View {
    let url: URL

    var body: some View {
        Link(destination: url) { IconLabel(title: "Open Bambuddy on the web", symbol: "safari", tint: .blue) }
            .foregroundStyle(.primary)
    }
}

// MARK: - Stats

struct StatsView: View {
    @State private var range = 7
    @State private var stats: ArchiveStats?
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Picker("Range", selection: $range) {
                    Text("Today").tag(1)
                    Text("7 days").tag(7)
                    Text("30 days").tag(30)
                    Text("Year").tag(365)
                }
                .pickerStyle(.segmented)
                if let error { Text(error).font(.footnote).foregroundStyle(Color.statusError) }
                if let s = stats {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        tile("Prints", "\(s.totalPrints ?? 0)", "printer.fill")
                        tile("Success rate", s.successRate.map { "\(Int(($0 * 100).rounded()))%" } ?? "–", "checkmark.seal.fill",
                             tint: (s.successRate ?? 1) < 0.85 ? .statusWarning : .accentTeal)
                        tile("Print time", formatHours(s.totalPrintTimeHours ?? 0), "clock.fill")
                        tile("Filament", formatGrams(s.totalFilamentGrams ?? 0), "scribble.variable")
                        tile("Failed", "\(s.failedPrints ?? 0)", "xmark.octagon.fill", tint: (s.failedPrints ?? 0) > 0 ? .statusError : .textSecondary)
                        tile("Cancelled", "\(s.cancelledPrints ?? 0)", "stop.circle.fill", tint: .textSecondary)
                        if let cost = s.totalCost, cost > 0 {
                            tile("Cost", cost.formatted(.currency(code: Locale.current.currency?.identifier ?? "USD")), "dollarsign.circle.fill")
                        }
                        if let kwh = s.totalEnergyKwh, kwh > 0 {
                            tile("Energy", String(format: "%.1f kWh", kwh), "bolt.fill")
                        }
                    }
                } else if error == nil {
                    ProgressView().padding(.top, 40)
                }
            }
            .padding()
        }
        .background(Color.bgPrimary)
        .navigationTitle("Stats")
        .task(id: range) { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        do {
            stats = try await APIClient.shared.stats(days: range)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func tile(_ label: String, _ value: String, _ symbol: String, tint: Color = .accentTeal) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: symbol).foregroundStyle(tint)
                Text(value).font(.title2.weight(.bold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.6)
                Text(label).font(.caption).foregroundStyle(Color.textMuted)
            }
        }
    }
}

// MARK: - Activity

struct ActivityView: View {
    @State private var entries: [NotificationLogEntry] = []
    @State private var error: String?

    var body: some View {
        List {
            if let error { Text(error).font(.footnote).foregroundStyle(Color.statusError) }
            ForEach(entries) { e in
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(e.title ?? e.eventType ?? "Event").font(.subheadline.weight(.medium))
                        Spacer()
                        if let d = e.createdAt { Text(d, format: .relative(presentation: .named)).font(.caption2).foregroundStyle(Color.textMuted) }
                    }
                    if let m = e.message, !m.isEmpty { Text(m).font(.caption).foregroundStyle(Color.textSecondary).lineLimit(3) }
                    if let p = e.printerName { Text(p).font(.caption2).foregroundStyle(Color.textMuted) }
                }
            }
        }
        .farmBackground()
        .navigationTitle("Activity")
        .overlay { if entries.isEmpty, error == nil { ContentUnavailableView("No recent activity", systemImage: "bell") } }
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        do {
            // One event per print, not one per notification provider.
            let all = try await APIClient.shared.activity()
            // Same event, one row per provider, seconds apart: keep the first within a minute.
            var kept: [NotificationLogEntry] = []
            for e in all {
                let dup = kept.contains { k in
                    k.eventType == e.eventType && k.title == e.title && k.message == e.message
                        && abs((k.createdAt ?? .distantPast).timeIntervalSince(e.createdAt ?? .distantPast)) < 60
                }
                if !dup { kept.append(e) }
            }
            entries = kept
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - Library

struct LibraryBrowser: View {
    let folder: LibraryFolder?
    var onPick: ((LibraryFile) -> Void)?
    @EnvironmentObject private var farm: FarmStore
    @State private var folders: [LibraryFolder] = []
    @State private var files: [LibraryFile] = []
    @State private var queuing: LibraryFile?
    @State private var error: String?

    var body: some View {
        List {
            if let error { Text(error).font(.footnote).foregroundStyle(Color.statusError) }
            let subfolders = flatten(folders).filter { $0.parentId == folder?.id }
            if !subfolders.isEmpty {
                Section {
                    ForEach(subfolders) { f in
                        NavigationLink { LibraryBrowser(folder: f, onPick: onPick).navigationTitle(f.name) } label: {
                            HStack {
                                Label(f.name, systemImage: "folder.fill").foregroundStyle(.primary)
                                Spacer()
                                if let n = f.fileCount, n > 0 { Text("\(n)").font(.caption).foregroundStyle(Color.textMuted) }
                            }
                        }
                    }
                }
            }
            Section {
                ForEach(files) { file in
                    Button { pick(file) } label: { fileRow(file) }
                        .buttonStyle(.plain)
                        .disabled(!file.isSliced && onPick != nil)
                }
            }
        }
        .farmBackground()
        .overlay { if files.isEmpty, folders.isEmpty, error == nil { ContentUnavailableView("Empty folder", systemImage: "folder") } }
        .task { await load() }
        .refreshable { await load() }
        .sheet(item: $queuing) { file in
            TargetPicker(title: file.name, slicedFor: file.slicedForModel, archiveId: nil, libraryFileId: file.id) { request in
                try await APIClient.shared.addToQueue(QueueCreateBody(archiveId: nil, libraryFileId: file.id, request: request))
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            }
        }
    }

    private func fileRow(_ file: LibraryFile) -> some View {
        HStack(spacing: 12) {
            RemoteImage(path: "library/files/\(file.id)/thumbnail")
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(file.name).font(.subheadline).lineLimit(1)
                HStack(spacing: 6) {
                    if let model = file.slicedForModel { Text(Printer.modelNames[model] ?? model) }
                    if let s = file.printTimeSeconds, s > 0 { Text(formatMinutes(s / 60)) }
                    if !file.isSliced { Text("Not sliced") }
                }
                .font(.caption).foregroundStyle(Color.textMuted)
            }
            Spacer()
            if file.isSliced, farm.canQueue { Image(systemName: "plus.circle").foregroundStyle(Color.accentTeal) }
        }
        .contentShape(Rectangle())
    }

    /// /library/folders may come back as a tree or flat; normalize to flat.
    private func flatten(_ list: [LibraryFolder]) -> [LibraryFolder] {
        list.flatMap { [$0] + flatten($0.children ?? []) }
    }

    private func pick(_ file: LibraryFile) {
        guard file.isSliced else { return }
        if let onPick { onPick(file) } else if farm.canQueue { queuing = file }
    }

    private func load() async {
        do {
            folders = try await APIClient.shared.libraryFolders()
            files = try await APIClient.shared.libraryFiles(folderId: folder?.id)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}
