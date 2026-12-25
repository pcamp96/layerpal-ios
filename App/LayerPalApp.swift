import SwiftUI

@main
struct LayerPalApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var push = PushManager.shared
    @StateObject private var hub = FarmHub.shared
    @StateObject private var servers = ServerList.shared

    init() {
        // Before anything reads the server settings: a single-server install becomes profile 1.
        ServerStore.current.migrateIfNeeded()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(push)
                .environmentObject(hub)
                // The per-server screens get the active server's store.
                .environmentObject(hub.activeStore)
                .environmentObject(servers)
                .tint(.accentTeal)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var push: PushManager
    @EnvironmentObject private var hub: FarmHub
    @EnvironmentObject private var servers: ServerList
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var tab = Tab.farm
    @State private var sidebarSelection: SidebarItem? = .farm
    @State private var needsSetup = ServerConfig.serverURL == nil
    #if DEBUG
        @State private var debugScreen = DebugScreen.requested
    #endif

    enum Tab { case farm, queue, prints, more }

    var body: some View {
        Group {
            if sizeClass == .regular {
                SidebarRootView(selection: $sidebarSelection)
            } else {
                tabs
            }
        }
        // Keep the place when the window changes between iPad and iPhone layouts
        // (rotation in Split View, Stage Manager resizing).
        .onChange(of: sizeClass) { _, new in
            if new == .regular {
                if sidebarSelection?.tab != tab { sidebarSelection = SidebarItem(tab: tab) }
            } else if let selection = sidebarSelection {
                tab = selection.tab
            }
        }
        .onChange(of: push.openPrinter) { _, target in
            if target != nil { tab = .farm; sidebarSelection = .farm }
        }
        .onChange(of: servers.servers) { _, _ in hub.sync() }
        .onChange(of: servers.activeID) { _, _ in
            // The admin session follows the active server (the per-server screens get its store).
            AdminSession.shared.activeServerChanged()
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active: hub.start(); push.collapseCard(); Task { await hub.refresh() }
            case .background: hub.stop()
            default: break
            }
        }
        .onAppear {
            hub.start()
            #if DEBUG
                // Simulator screenshots: `-startTab queue|prints|more`, `-openPrinter <name>`.
                switch UserDefaults.standard.string(forKey: "startTab") {
                case "queue": tab = .queue; sidebarSelection = .queue
                case "prints": tab = .prints; sidebarSelection = .prints
                case "more": tab = .more
                case let screen?: if let item = MoreItem(rawValue: screen) { tab = .more; sidebarSelection = .more(item) }
                default: break
                }
                if let name = UserDefaults.standard.string(forKey: "openPrinter") { push.openPrinter = .init(name: name) }
            #endif
        }
        #if DEBUG
        .fullScreenCover(item: $debugScreen) { $0.view }
        #endif
        .fullScreenCover(isPresented: $needsSetup) {
            NavigationStack {
                SettingsView(onSaved: {
                    needsSetup = false
                    hub.reconnectAll()
                })
            }
            .readableContentWidth(640)
        }
    }

    private var tabs: some View {
        TabView(selection: $tab) {
            FarmView()
                .tabItem { Label("Farm", systemImage: "square.grid.2x2.fill") }
                .tag(Tab.farm)
                .badge(hub.needsAttentionCount)
            // Per-server tabs start over on a server switch, so no screen keeps the previous server's data.
            QueueView()
                .id(servers.activeID)
                .serverSwitcherBar()
                .tabItem { Label("Queue", systemImage: "list.number") }
                .tag(Tab.queue)
            NavigationStack { ArchiveListView() }
                .id(servers.activeID)
                .serverSwitcherBar()
                .tabItem { Label("Prints", systemImage: "clock.arrow.circlepath") }
                .tag(Tab.prints)
            MoreView()
                .tabItem { Label("More", systemImage: "ellipsis.circle.fill") }
                .tag(Tab.more)
        }
    }
}
