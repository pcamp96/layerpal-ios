import SwiftUI

/// What the iPad sidebar can show: the three iPhone tabs, the servers, then every More screen.
enum SidebarItem: Hashable {
    case farm, queue, prints
    case server(UUID), addServer
    case more(MoreItem)

    var tab: RootView.Tab {
        switch self {
        case .farm: .farm
        case .queue: .queue
        case .prints: .prints
        case .server, .addServer, .more: .more
        }
    }

    init(tab: RootView.Tab) {
        switch tab {
        case .farm: self = .farm
        case .queue: self = .queue
        case .prints: self = .prints
        case .more: self = .more(.settings)
        }
    }
}

/// Regular-width (iPad) root: a sidebar with every section and the selected
/// screen beside it, instead of a phone tab bar with a More list.
struct SidebarRootView: View {
    @Binding var selection: SidebarItem?
    @EnvironmentObject private var farm: FarmStore
    @EnvironmentObject private var hub: FarmHub
    @EnvironmentObject private var servers: ServerList
    @ObservedObject private var admin = AdminSession.shared
    @ObservedObject private var badges = MoreBadges.shared
    @State private var columns = NavigationSplitViewVisibility.automatic

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            List(selection: $selection) {
                Section {
                    NavigationLink(value: SidebarItem.farm) {
                        IconLabel(title: "Farm", symbol: "square.grid.2x2.fill", tint: .accentTeal)
                    }
                    .badge(hub.needsAttentionCount)
                    NavigationLink(value: SidebarItem.queue) {
                        IconLabel(title: "Queue", symbol: "list.number", tint: .accentTeal)
                    }
                    NavigationLink(value: SidebarItem.prints) {
                        IconLabel(title: "Prints", symbol: "clock.arrow.circlepath", tint: .accentTeal)
                    }
                }
                Section {
                    ForEach(servers.servers) { server in
                        NavigationLink(value: SidebarItem.server(server.id)) { ServerStatusRow(server: server) }
                    }
                    .onMove { servers.move(fromOffsets: $0, toOffset: $1) }
                    NavigationLink(value: SidebarItem.addServer) {
                        Label("Add a server", systemImage: "plus.circle").foregroundStyle(Color.accentTeal)
                    }
                } header: {
                    ServersHeader()
                }
                ForEach(MoreItem.Group.allCases, id: \.self) { group in
                    Section {
                        if group == .admin { AdminSessionRow() }
                        ForEach(MoreItem.visible(in: group, farm: farm, admin: admin)) { item in
                            NavigationLink(value: SidebarItem.more(item)) { MoreItemLabel(item: item) }
                        }
                        if group == .app, let url = ServerConfig.serverURL {
                            OpenBambuddyLink(url: url)
                        }
                    } header: {
                        Text(group.rawValue)
                    }
                }
            }
            .listStyle(.sidebar)
            .navigationTitle("LayerPal")
            .navigationSplitViewColumnWidth(min: 260, ideal: 300, max: 360)
            .task(id: servers.activeID) {
                await admin.refreshStatus()
                await badges.load()
            }
            #if DEBUG
            // Simulator screenshots: `-sidebar hidden` shows the detail at full width, `-sidebar shown` the sidebar too.
            .onAppear {
                switch UserDefaults.standard.string(forKey: "sidebar") {
                case "hidden": columns = .detailOnly
                case "shown": columns = .all
                default: break
                }
            }
            #endif
        } detail: {
            detail
                // A per-server screen starts over on a server switch, so it never keeps the previous server's data.
                .id(DetailID(selection: selection, server: followsServer ? servers.activeID : nil))
                .serverSwitcherBar(followsServer)
        }
        // A removed server's page has nothing left to show.
        .onChange(of: servers.servers) { _, list in
            if case let .server(id) = selection, !list.contains(where: { $0.id == id }) { selection = .farm }
        }
    }

    private struct DetailID: Hashable {
        let selection: SidebarItem?
        let server: UUID?
    }

    /// The farm and the camera wall show every server; Settings lists them.
    private var followsServer: Bool {
        switch selection ?? .farm {
        case .farm, .server, .addServer: false
        case .queue, .prints: true
        case let .more(item): item.followsSelectedServer
        }
    }

    @ViewBuilder private var detail: some View {
        switch selection ?? .farm {
        case .farm:
            // The farm grid and printer detail lay out for the full width themselves.
            FarmView()
        case .queue:
            QueueView().readableContentWidth(820)
        case .prints:
            NavigationStack { ArchiveListView() }.readableContentWidth(820)
        case let .server(id):
            NavigationStack { ServerDetailView(serverID: id, onChanged: { hub.reconnectAll() }) }.readableContentWidth()
        case .addServer:
            NavigationStack {
                ServerConnectScreen(existing: nil) { profile in
                    selection = .server(profile.id)
                    hub.reconnectAll()
                }
            }
            .readableContentWidth()
        case .more(.camWall):
            NavigationStack { CamWallView() }
        case let .more(item):
            NavigationStack { item.destination(farm: farm) }.readableContentWidth()
        }
    }
}
