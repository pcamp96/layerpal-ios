import SwiftUI

/// Every screen reachable from More. The iPhone More tab lists them; the iPad
/// sidebar shows the same items directly, so both stay in step.
enum MoreItem: String, CaseIterable, Identifiable, Hashable {
    // Farm
    case camWall, locations, smartPlugs, firmware
    // Work
    case projects, library, inventory, maintenance, stats, printLog, pendingUploads, activity,
         profiles, pipelines, modelSources, finance, filamentCatalog, spoolLabels, integrations, links
    // Admin
    case printersAdmin, notificationsAdmin, users, apiKeys, bambuddySettings, virtualPrinters,
         accessTokens, backups, updates, support, purge, system
    // You, App
    case account, settings

    var id: String { rawValue }

    enum Group: String, CaseIterable {
        case farm = "Farm", work = "Work", admin = "Admin", you = "You", app = "App"
    }

    var group: Group {
        switch self {
        case .camWall, .locations, .smartPlugs, .firmware: .farm
        case .projects, .library, .inventory, .maintenance, .stats, .printLog, .pendingUploads, .activity,
             .profiles, .pipelines, .modelSources, .finance, .filamentCatalog, .spoolLabels, .integrations, .links: .work
        case .account: .you
        case .settings: .app
        default: .admin
        }
    }

    var title: String {
        switch self {
        case .camWall: "Camera wall"
        case .locations: "Locations"
        case .smartPlugs: "Smart plugs"
        case .firmware: "Firmware"
        case .projects: "Projects"
        case .library: "Library"
        case .inventory: "Inventory"
        case .maintenance: "Maintenance"
        case .stats: "Stats"
        case .printLog: "Print log"
        case .pendingUploads: "Pending uploads"
        case .activity: "Activity"
        case .profiles: "Profiles & K-values"
        case .pipelines: "Pipelines"
        case .modelSources: "Model sources"
        case .finance: "Finance"
        case .filamentCatalog: "Filament catalog"
        case .spoolLabels: "Spool labels"
        case .integrations: "Integrations"
        case .links: "Links"
        case .printersAdmin: "Printers"
        case .notificationsAdmin: "Notifications"
        case .users: "Users & groups"
        case .apiKeys: "API keys"
        case .bambuddySettings: "Bambuddy settings"
        case .virtualPrinters: "Virtual printers"
        case .accessTokens: "Access tokens"
        case .backups: "Backups"
        case .updates: "Bambuddy updates"
        case .support: "Support & logs"
        case .purge: "Purge"
        case .system: "System"
        case .account: "Account & security"
        case .settings: "LayerPal settings"
        }
    }

    var symbol: String {
        switch self {
        case .camWall: "video.fill"
        case .locations: "mappin.and.ellipse"
        case .smartPlugs: "powerplug.fill"
        case .firmware: "cpu.fill"
        case .projects: "square.stack.3d.up.fill"
        case .library: "folder.fill"
        case .inventory: "cylinder.split.1x2.fill"
        case .maintenance: "wrench.and.screwdriver.fill"
        case .stats: "chart.bar.fill"
        case .printLog: "list.bullet.rectangle.fill"
        case .pendingUploads: "tray.and.arrow.down.fill"
        case .activity: "bell.badge.fill"
        case .profiles: "slider.vertical.3"
        case .pipelines: "arrow.triangle.branch"
        case .modelSources: "shippingbox.fill"
        case .finance: "dollarsign.circle.fill"
        case .filamentCatalog: "books.vertical.fill"
        case .spoolLabels: "tag.fill"
        case .integrations: "puzzlepiece.extension.fill"
        case .links: "link"
        case .printersAdmin: "printer.fill"
        case .notificationsAdmin: "bell.fill"
        case .users: "person.2.fill"
        case .apiKeys: "key.fill"
        case .bambuddySettings: "slider.horizontal.3"
        case .virtualPrinters: "printer.dotmatrix.fill"
        case .accessTokens: "key.horizontal.fill"
        case .backups: "externaldrive.fill.badge.timemachine"
        case .updates: "arrow.down.circle.fill"
        case .support: "stethoscope"
        case .purge: "trash.fill"
        case .system: "server.rack"
        case .account: "person.crop.circle.fill"
        case .settings: "gearshape.fill"
        }
    }

    var tint: Color {
        switch self {
        case .camWall, .printLog, .system: .teal
        case .locations, .library: .statusFinished
        case .smartPlugs: .statusWarning
        case .firmware, .pendingUploads, .virtualPrinters: .indigo
        case .projects: .pink
        case .inventory, .filamentCatalog, .apiKeys: .purple
        case .maintenance, .spoolLabels, .notificationsAdmin: .orange
        case .stats, .printersAdmin, .updates: .accentTeal
        case .activity: .statusError
        case .profiles: .cyan
        case .pipelines: .mint
        case .modelSources: .brown
        case .finance: .green
        case .integrations, .links, .users, .backups, .account: .blue
        case .accessTokens: .yellow
        case .support: .red
        case .bambuddySettings, .purge, .settings: .gray
        }
    }

    /// Before admin sign-in every admin row shows (the screen asks for a login);
    /// afterwards rows the account has no permission for are hidden.
    @MainActor func isVisible(farm: FarmStore, admin: AdminSession) -> Bool {
        func adminShows(_ permission: String) -> Bool { !admin.isSignedIn || admin.can(permission) }
        switch self {
        case .camWall: return farm.can("camera:view")
        case .smartPlugs: return farm.can("smart_plugs:read")
        case .firmware: return farm.can("firmware:read")
        case .projects: return farm.can("projects:read")
        case .pendingUploads: return farm.can("queue:read_all") || farm.can("queue:read_own")
        case .pipelines: return farm.can("pipelines:read")
        case .links: return farm.can("external_links:read")
        case .printersAdmin: return adminShows("printers:read")
        case .notificationsAdmin: return adminShows("notifications:read")
        case .users: return adminShows("users:read")
        case .apiKeys: return adminShows("api_keys:read")
        case .bambuddySettings, .virtualPrinters: return adminShows("settings:read")
        case .accessTokens: return adminShows("camera:view")
        case .system: return adminShows("system:read")
        default: return true
        }
    }

    @MainActor @ViewBuilder func destination(farm: FarmStore) -> some View {
        switch self {
        case .camWall: CamWallView()
        case .locations: LocationsView()
        case .smartPlugs: SmartPlugsView()
        case .firmware: FirmwareView()
        case .projects: ProjectsView()
        case .library: LibraryHomeView()
        case .inventory: InventoryHomeView()
        case .maintenance: MaintenanceHomeView()
        case .stats: StatsDashboardView()
        case .printLog: PrintLogView()
        case .pendingUploads: PendingUploadsView()
        case .activity: ActivityView()
        case .profiles: ProfilesView()
        case .pipelines: PipelinesView()
        case .modelSources: ModelSourcesView()
        case .finance: FinanceView()
        case .filamentCatalog: FilamentCatalogView()
        case .spoolLabels: LabelTemplatesView()
        case .integrations: IntegrationsView()
        case .links: ExternalLinksView()
        case .printersAdmin: PrintersAdminView()
        case .notificationsAdmin: NotificationsAdminView()
        case .users: UsersAdminView()
        case .apiKeys: APIKeysAdminView()
        case .bambuddySettings: SettingsAdminView()
        case .virtualPrinters: VirtualPrintersView()
        case .accessTokens: TokensView()
        case .backups: BackupsView()
        case .updates: UpdatesView()
        case .support: SupportView()
        case .purge: PurgeView()
        case .system: SystemInfoView()
        case .account: AccountView()
        case .settings: SettingsView(onSaved: { FarmHub.shared.reconnectAll() })
        }
    }

    @MainActor static func visible(in group: Group, farm: FarmStore, admin: AdminSession) -> [MoreItem] {
        allCases.filter { $0.group == group && $0.isVisible(farm: farm, admin: admin) }
    }
}

/// Counts shown next to Inventory, Maintenance and Pending uploads, shared by
/// the More list and the iPad sidebar.
@MainActor final class MoreBadges: ObservableObject {
    static let shared = MoreBadges()
    @Published private(set) var maintenanceDue = 0
    @Published private(set) var lowSpools = 0
    @Published private(set) var pendingUploads = 0

    func load() async {
        maintenanceDue = ((try? await APIClient.shared.maintenanceOverview()) ?? []).reduce(0) { $0 + ($1.dueCount ?? 0) }
        lowSpools = ((try? await APIClient.shared.spools()) ?? []).filter { $0.remainingFraction < 0.2 }.count
        pendingUploads = await PendingUploadsBadge.count()
    }

    /// Count and badge color for an item, or nil when it has no badge to show.
    func badge(for item: MoreItem) -> (count: Int, tint: Color)? {
        let value: (Int, Color)? = switch item {
        case .inventory: (lowSpools, .statusWarning)
        case .maintenance: (maintenanceDue, .statusError)
        case .pendingUploads: (pendingUploads, .statusFinished)
        default: nil
        }
        guard let value, value.0 > 0 else { return nil }
        return (value.0, value.1)
    }
}

/// A More row: icon tile, title and an optional count badge.
struct MoreItemLabel: View {
    let item: MoreItem
    @ObservedObject var badges = MoreBadges.shared

    var body: some View {
        HStack {
            IconLabel(title: item.title, symbol: item.symbol, tint: item.tint)
            Spacer()
            if let badge = badges.badge(for: item) {
                Text("\(badge.count)").font(.caption.weight(.bold).monospacedDigit())
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(badge.tint, in: Capsule()).foregroundStyle(.white)
            }
        }
    }
}
