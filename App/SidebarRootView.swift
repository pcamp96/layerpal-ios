import SwiftUI

/// What the iPad sidebar can show: the three iPhone tabs, then every More screen.
enum SidebarItem: Hashable {
    case farm, queue, prints
    case more(MoreItem)

    var tab: RootView.Tab {
        switch self {
        case .farm: .farm
        case .queue: .queue
        case .prints: .prints
        case .more: .more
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
                    .badge(farm.needsAttention.count)
                    NavigationLink(value: SidebarItem.queue) {
                        IconLabel(title: "Queue", symbol: "list.number", tint: .accentTeal)
                    }
                    NavigationLink(value: SidebarItem.prints) {
                        IconLabel(title: "Prints", symbol: "clock.arrow.circlepath", tint: .accentTeal)
                    }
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
            .task {
                await admin.refreshStatus()
                await badges.load()
            }
            #if DEBUG
            // Simulator screenshots: `-sidebar hidden` shows the detail at full width.
            .onAppear { if UserDefaults.standard.string(forKey: "sidebar") == "hidden" { columns = .detailOnly } }
            #endif
        } detail: {
            detail
                .id(selection)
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
        case .more(.camWall):
            NavigationStack { CamWallView() }
        case let .more(item):
            NavigationStack { item.destination(farm: farm) }.readableContentWidth()
        }
    }
}
