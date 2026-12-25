import SwiftUI

@main
struct LayerPalApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var push = PushManager.shared
    @StateObject private var farm = FarmStore.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(push)
                .environmentObject(farm)
                .tint(.accentTeal)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var push: PushManager
    @EnvironmentObject private var farm: FarmStore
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
        .onChange(of: push.openPrinterName) { _, name in
            if name != nil { tab = .farm; sidebarSelection = .farm }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active: farm.start(); push.collapseCard(); Task { await farm.refresh() }
            case .background: farm.stop()
            default: break
            }
        }
        .onAppear {
            farm.start()
            #if DEBUG
                // Simulator screenshots: `-startTab queue|prints|more`, `-openPrinter <name>`.
                switch UserDefaults.standard.string(forKey: "startTab") {
                case "queue": tab = .queue; sidebarSelection = .queue
                case "prints": tab = .prints; sidebarSelection = .prints
                case "more": tab = .more
                case let screen?: if let item = MoreItem(rawValue: screen) { tab = .more; sidebarSelection = .more(item) }
                default: break
                }
                if let name = UserDefaults.standard.string(forKey: "openPrinter") { push.openPrinterName = name }
            #endif
        }
        .ageCheck(isReady: isReadyForAgeCheck)
        #if DEBUG
        .fullScreenCover(item: $debugScreen) { $0.view }
        #endif
        .fullScreenCover(isPresented: $needsSetup) {
            NavigationStack {
                SettingsView(onSaved: {
                    needsSetup = false
                    farm.restart()
                })
            }
            .readableContentWidth(640)
        }
    }

    /// Setup asks for notifications right after it closes, so the age range waits for that answer too.
    private var isReadyForAgeCheck: Bool {
        #if DEBUG
            if debugScreen != nil { return false }
        #endif
        return scenePhase == .active && !needsSetup && push.authorization != .notDetermined
    }

    private var tabs: some View {
        TabView(selection: $tab) {
            FarmView()
                .tabItem { Label("Farm", systemImage: "square.grid.2x2.fill") }
                .tag(Tab.farm)
                .badge(farm.needsAttention.count)
            QueueView()
                .tabItem { Label("Queue", systemImage: "list.number") }
                .tag(Tab.queue)
            NavigationStack { ArchiveListView() }
                .tabItem { Label("Prints", systemImage: "clock.arrow.circlepath") }
                .tag(Tab.prints)
            MoreView()
                .tabItem { Label("More", systemImage: "ellipsis.circle.fill") }
                .tag(Tab.more)
        }
    }
}
