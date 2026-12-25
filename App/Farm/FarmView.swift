import SwiftUI

/// Home tab: the whole farm at a glance, built to scale from 3 printers to 80+.
/// With more than one server, every server's printers show here, each server in its own section.
struct FarmView: View {
    @EnvironmentObject private var hub: FarmHub
    @EnvironmentObject private var servers: ServerList
    @EnvironmentObject private var push: PushManager
    @Environment(\.horizontalSizeClass) private var sizeClass
    @AppStorage("farm.layout") private var layoutRaw = Layout.auto.rawValue
    @AppStorage("farm.sort") private var sortRaw = Sort.status.rawValue
    @State private var filter: FarmState?
    @State private var locationFilter: String?
    @State private var search = ""
    @State private var path = NavigationPath()
    @State private var showClearPlates = false

    enum Layout: String, CaseIterable { case auto, cards, compact }
    enum Sort: String, CaseIterable {
        case status, finishing, name
        var label: String { switch self { case .status: "Status"; case .finishing: "Finishing soonest"; case .name: "Name" } }
    }

    private var layout: Layout { Layout(rawValue: layoutRaw) ?? .auto }
    private var sort: Sort { Sort(rawValue: sortRaw) ?? .status }
    private var compact: Bool { layout == .compact || (layout == .auto && hub.items.count > 12) }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14, pinnedViews: []) {
                    if hub.stores.isEmpty {
                        EmptyStateCard(title: "Connect your Bambuddy",
                                       message: "Add your server in Settings to see your farm.", symbol: "server.rack")
                    } else {
                        FarmSummaryLine()
                        HStack(spacing: 8) {
                            StatusStrip(filter: $filter)
                            if hub.locations.count > 1 { locationMenu }
                        }
                        if !hub.isMultiServer, let only = hub.stores.first {
                            ConnectionBanner().printerScope(only)
                        }
                        let attention = hub.needsAttention.filter { inSelectedLocation($0.printer) }
                        if filter == nil, search.isEmpty, !attention.isEmpty {
                            NeedsAttentionSection(items: attention)
                        }
                        if hub.isMultiServer {
                            ForEach(hub.stores, id: \.serverID) { store in
                                ServerFarmSection(store: store) { printerSections(for: store) }
                            }
                        } else if let only = hub.stores.first {
                            printerSections(for: only)
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 24)
            }
            .background(Color.bgPrimary)
            .navigationTitle("Farm")
            .navigationDestination(for: ServerPage.self) { page in
                ServerDetailView(serverID: page.id, onChanged: { hub.reconnectAll() })
            }
            .navigationDestination(for: PrinterRef.self) { ref in
                if let store = hub.store(for: ref) {
                    PrinterDetailView(printerId: ref.printerID).printerScope(store)
                } else {
                    ContentUnavailableView("Printer unavailable", systemImage: "printer",
                                           description: Text("Its server was removed from LayerPal."))
                }
            }
            .searchable(text: $search, prompt: "Printers, jobs, locations")
            .refreshable { await hub.refresh() }
            .toolbar { toolbar }
            .sheet(isPresented: $showClearPlates) { ClearPlateScanView() }
            .onChange(of: push.openPrinter) { _, target in open(target) }
            .onChange(of: hub.items) { _, _ in open(push.openPrinter) }
            .onAppear { open(push.openPrinter) }
        }
    }

    // MARK: Sections

    @ViewBuilder private func printerSections(for store: FarmStore) -> some View {
        let shown = filtered(store)
        if shown.isEmpty, !store.printers.isEmpty {
            EmptyStateCard(title: "No printers match", message: filter.map { "Nothing is \($0.label.lowercased()) right now." } ?? "Try a different search.",
                           symbol: "line.3.horizontal.decrease.circle")
        }
        let groups = grouped(shown, in: store)
        ForEach(groups, id: \.0) { location, printers in
            VStack(alignment: .leading, spacing: 8) {
                if groups.count > 1 {
                    SectionHeader(title: location.isEmpty ? "No location" : location, trailing: "\(printers.count)")
                }
                if compact, sizeClass == .regular {
                    // iPad: compact rows flow into columns instead of one long list.
                    LazyVGrid(columns: adaptiveCardColumns(sizeClass, minimum: 300, spacing: 10), spacing: 10) {
                        ForEach(printers) { printer in
                            NavigationLink(value: ref(printer, store)) { Card(padding: 0) { CompactPrinterRow(printer: printer) } }
                                .buttonStyle(.plain)
                        }
                    }
                } else if compact {
                    Card(padding: 0) {
                        VStack(spacing: 0) {
                            ForEach(Array(printers.enumerated()), id: \.element.id) { index, printer in
                                NavigationLink(value: ref(printer, store)) { CompactPrinterRow(printer: printer) }
                                    .buttonStyle(.plain)
                                if index < printers.count - 1 { Divider().padding(.leading, 34) }
                            }
                        }
                    }
                } else {
                    LazyVGrid(columns: adaptiveCardColumns(sizeClass), spacing: 14) {
                        ForEach(printers) { printer in
                            NavigationLink(value: ref(printer, store)) { PrinterCard(printer: printer) }.buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .printerScope(store)
    }

    private func ref(_ printer: Printer, _ store: FarmStore) -> PrinterRef {
        PrinterRef(serverID: store.serverID ?? UUID(), printerID: printer.id)
    }

    private func filtered(_ store: FarmStore) -> [Printer] {
        var list = store.activePrinters
        if let filter { list = list.filter { store.state($0.id) == filter } }
        list = list.filter(inSelectedLocation)
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        if !q.isEmpty {
            list = list.filter { p in
                [p.name, p.displayModel, p.location ?? "", store.statuses[p.id]?.jobName ?? "", store.server?.name ?? ""]
                    .contains { $0.lowercased().contains(q) }
            }
        }
        switch sort {
        case .name:
            list.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .finishing:
            list.sort { (store.statuses[$0.id]?.isPrinting == true ? store.statuses[$0.id]?.remainingTime ?? .max : .max)
                < (store.statuses[$1.id]?.isPrinting == true ? store.statuses[$1.id]?.remainingTime ?? .max : .max) }
        case .status:
            let order = FarmState.allCases
            list.sort {
                let a = order.firstIndex(of: store.state($0.id)) ?? 0, b = order.firstIndex(of: store.state($1.id)) ?? 0
                return a == b ? $0.name.localizedStandardCompare($1.name) == .orderedAscending : a < b
            }
        }
        return list
    }

    private func inSelectedLocation(_ printer: Printer) -> Bool {
        guard let locationFilter else { return true }
        return (printer.location ?? "") == locationFilter
    }

    private var locationMenu: some View {
        Menu {
            Picker("Location", selection: $locationFilter) {
                Text("All locations").tag(String?.none)
                ForEach(hub.locations, id: \.self) { Text($0.isEmpty ? "No location" : $0).tag(String?.some($0)) }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "mappin.and.ellipse")
                if let locationFilter { Text(locationFilter.isEmpty ? "None" : locationFilter).lineLimit(1).frame(maxWidth: 110) }
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(locationFilter == nil ? Color.bgCard : Color.accentTeal.opacity(0.18), in: Capsule())
            .overlay(Capsule().stroke(locationFilter == nil ? Color.hairline : Color.accentTeal.opacity(0.6), lineWidth: 0.75))
        }
        .accessibilityLabel(locationFilter.map { "Location filter, \($0.isEmpty ? "no location" : $0)" } ?? "Filter by location")
    }

    private func grouped(_ list: [Printer], in store: FarmStore) -> [(String, [Printer])] {
        let byLocation = Dictionary(grouping: list) { $0.location ?? "" }
        return store.locations.compactMap { loc in byLocation[loc].map { (loc, $0) } }
    }

    /// Opens the printer a notification is about, on the server that sent it.
    private func open(_ target: PushManager.PrinterTarget?) {
        guard let target, let item = hub.find(name: target.name, serverKey: target.serverKey) else { return }
        path = NavigationPath([item.id])
        push.openPrinter = nil
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if hub.stores.contains(where: { $0.can("camera:view") }) {
            ToolbarItem(placement: .topBarLeading) {
                NavigationLink { CamWallView() } label: { Image(systemName: "video.fill") }
                    .accessibilityLabel("Camera wall")
            }
        }
        if hub.stores.contains(where: { $0.can("printers:clear_plate") }) {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showClearPlates = true } label: { Image(systemName: "qrcode.viewfinder") }
                    .accessibilityLabel("Clear plates by scanning plate tags")
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Picker("Layout", selection: $layoutRaw) {
                    Label("Automatic", systemImage: "wand.and.stars").tag(Layout.auto.rawValue)
                    Label("Cards", systemImage: "rectangle.grid.1x2").tag(Layout.cards.rawValue)
                    Label("Compact", systemImage: "list.bullet").tag(Layout.compact.rawValue)
                }
                Picker("Sort", selection: $sortRaw) {
                    ForEach(Sort.allCases, id: \.rawValue) { Text($0.label).tag($0.rawValue) }
                }
            } label: {
                Image(systemName: "line.3.horizontal.decrease.circle")
            }
        }
    }
}

// MARK: - Server sections

/// A server's page, opened from its heading in the farm.
private struct ServerPage: Hashable {
    let id: UUID
}

/// One server's printers in the merged farm, headed by the server's name and how it's doing.
/// A server that's down, too old or turning the key down says so here; the others carry on.
/// The heading opens the server's page; long-press it to move the server up or down.
private struct ServerFarmSection<Content: View>: View {
    @ObservedObject var store: FarmStore
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let id = store.serverID {
                NavigationLink(value: ServerPage(id: id)) { heading }
                    .buttonStyle(.plain)
                    .contextMenu { ServerMenuItems(serverID: id) }
            } else {
                heading
            }
            ConnectionBanner().printerScope(store)
            if !store.connection.isBlocked { content }
        }
    }

    private var heading: some View {
        HStack(spacing: 8) {
            Image(systemName: "server.rack").font(.subheadline).foregroundStyle(Color.textMuted)
            Text(store.server?.name ?? "Server").font(.title3.weight(.semibold)).foregroundStyle(.primary)
            if !store.connection.isBlocked, !store.activePrinters.isEmpty {
                Text("\(store.activePrinters.count)").font(.subheadline.monospacedDigit()).foregroundStyle(Color.textMuted)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.textMuted)
        }
        .contentShape(Rectangle())
        .padding(.top, 6)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Summary

/// One compact line: "7 printing · next done in 12m · 3 idle".
private struct FarmSummaryLine: View {
    @EnvironmentObject private var hub: FarmHub

    var body: some View {
        if !hub.items.isEmpty {
            Text(text)
                .font(.footnote.monospacedDigit())
                .foregroundStyle(Color.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }

    private var text: String {
        var parts = ["\(hub.count(.printing)) printing"]
        if let r = hub.soonestRemaining { parts.append("next done in \(formatMinutes(r))") }
        let idle = hub.count(.idle)
        if idle > 0 { parts.append("\(idle) idle") }
        let attention = hub.needsAttentionCount
        if attention > 0 { parts.append("\(attention) need you") }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Status strip

private struct StatusStrip: View {
    @EnvironmentObject private var hub: FarmHub
    @Binding var filter: FarmState?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(label: "All", count: hub.items.count, color: .textSecondary, selected: filter == nil) { filter = nil }
                ForEach(FarmState.allCases) { state in
                    let n = hub.count(state)
                    if n > 0 || state == .printing {
                        chip(label: state.label, count: n, color: state.color, selected: filter == state) {
                            filter = filter == state ? nil : state
                        }
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func chip(label: String, count: Int, color: Color, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Circle().fill(color).frame(width: 7, height: 7)
                Text(label).font(.subheadline.weight(.medium))
                Text("\(count)").font(.subheadline.monospacedDigit()).foregroundStyle(Color.textMuted)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(selected ? color.opacity(0.18) : Color.bgCard, in: Capsule())
            .overlay(Capsule().stroke(selected ? color.opacity(0.6) : Color.hairline, lineWidth: 0.75))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(label), \(count)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// How one server's connection is doing (inside its printer scope).
private struct ConnectionBanner: View {
    @EnvironmentObject private var farm: FarmStore
    @EnvironmentObject private var servers: ServerList

    var body: some View {
        switch farm.connection {
        case .live, .connecting:
            EmptyView()
        case .polling:
            Label("Live updates paused, refreshing every 15 seconds", systemImage: "arrow.triangle.2.circlepath")
                .font(.footnote).foregroundStyle(Color.textMuted)
        case let .offline(message):
            problem(title: servers.isMultiServer ? "Can't reach \(name)" : "Can't reach Bambuddy", message: message,
                    symbol: "wifi.exclamationmark", tint: .statusError)
        case let .needsUpdate(version):
            problem(title: servers.isMultiServer ? "\(name) needs an update" : "This server needs an update",
                    message: "It runs Bambuddy \(version). LayerPal needs 1.3.0 or newer. Update the server, then pull to refresh.",
                    symbol: "arrow.up.circle", tint: .statusWarning)
        case .rejected:
            problem(title: servers.isMultiServer ? "Sign in to \(name) again" : "Sign in to Bambuddy again",
                    message: "The server turned LayerPal's key down. It may have been deleted, or your account changed.",
                    symbol: "key.slash", tint: .statusWarning, signIn: true)
        }
    }

    private var name: String { farm.server?.name ?? "this server" }

    private func problem(title: String, message: String, symbol: String, tint: Color, signIn: Bool = false) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.subheadline.weight(.semibold))
                        Text(message).font(.caption).foregroundStyle(Color.textMuted)
                    }
                } icon: {
                    Image(systemName: symbol).foregroundStyle(tint)
                }
                if signIn, let server = farm.server {
                    NavigationLink("Sign in again") {
                        ServerConnectScreen(existing: server) { _ in FarmHub.shared.reconnectAll() }
                    }
                    .font(.subheadline.weight(.medium))
                }
            }
        }
    }
}

// MARK: - Needs attention

private struct NeedsAttentionSection: View {
    @EnvironmentObject private var hub: FarmHub
    @Environment(\.horizontalSizeClass) private var sizeClass
    let items: [FarmHub.Item]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Needs you", trailing: "\(items.count)")
            LazyVGrid(columns: adaptiveCardColumns(sizeClass, spacing: 8), spacing: 8) {
                ForEach(items) { item in
                    if let store = hub.store(for: item.id) {
                        NavigationLink(value: item.id) { NeedsAttentionRow(printer: item.printer) }
                            .buttonStyle(.plain)
                            .printerScope(store)
                    }
                }
            }
        }
    }
}

/// One printer that needs a person, inside its printer scope.
private struct NeedsAttentionRow: View {
    @EnvironmentObject private var farm: FarmStore
    @Environment(\.api) private var api
    let printer: Printer

    var body: some View {
        let status = farm.statuses[printer.id]
        let state = farm.state(printer.id)
        Card(padding: 12) {
            HStack(spacing: 12) {
                Image(systemName: status?.awaitingPlateClear == true && state != .error ? "tray.and.arrow.up.fill" : state.symbol)
                    .font(.title3)
                    .foregroundStyle(state == .error ? Color.statusError : (state == .paused ? Color.statusWarning : Color.statusFinished))
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(printer.name).font(.subheadline.weight(.semibold))
                        ServerTag()
                    }
                    Text(reason(status, state)).font(.caption).foregroundStyle(Color.textSecondary).lineLimit(2)
                }
                Spacer()
                if status?.awaitingPlateClear == true, farm.can("printers:clear_plate") || farm.canControl {
                    Button("Cleared") { Task { try? await api.clearPlate(printer.id); await farm.refresh() } }
                        .buttonStyle(.borderedProminent).tint(.accentTeal).controlSize(.small)
                } else if state == .paused, farm.canControl(printer.id) {
                    Button("Resume") { Task { try? await api.resume(printer.id) } }
                        .buttonStyle(.borderedProminent).tint(.accentTeal).controlSize(.small)
                } else {
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(Color.textMuted)
                }
            }
        }
    }

    private func reason(_ status: PrinterStatus?, _ state: FarmState) -> String {
        if let problem = status?.problems.first {
            return problem.description ?? "Printer error \(problem.fullCode ?? problem.code ?? "")"
        }
        if status?.awaitingPlateClear == true {
            return state == .offline ? "Offline · plate still marked as needing a clear." : "Print done. Clear the plate so the queue can continue."
        }
        if state == .paused { return "Paused\(status.map { " at \(Int($0.progress ?? 0))%" } ?? "") · \(status?.jobName ?? "")" }
        return state.label
    }
}

/// The printer's server name, shown when more than one server is connected.
struct ServerTag: View {
    @Environment(\.server) private var server
    @EnvironmentObject private var servers: ServerList

    var body: some View {
        if servers.isMultiServer, let server {
            Text(server.name)
                .font(.caption2.weight(.medium))
                .foregroundStyle(Color.textSecondary)
                .lineLimit(1)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Color.bgRaised, in: Capsule())
                .accessibilityLabel("on \(server.name)")
        }
    }
}

// MARK: - Printer rows

struct PrinterCard: View {
    @EnvironmentObject private var farm: FarmStore
    let printer: Printer

    var body: some View {
        let status = farm.statuses[printer.id]
        let state = farm.state(printer.id)
        Card(padding: 12) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    StateDot(state: state)
                    Text(printer.name).font(.headline)
                    Text(printer.displayModel).font(.caption).foregroundStyle(Color.textMuted)
                    ServerTag()
                    Spacer()
                    Pill(text: status?.stgCurName?.isEmpty == false && state == .printing ? status!.stgCurName! : state.label,
                         tint: state.color)
                }
                if let status, status.isPrinting {
                    HStack(alignment: .top, spacing: 12) {
                        PrintThumbnail(printerId: printer.id, coverPath: status.coverUrl,
                                       cameraAllowed: farm.can("camera:view"))
                            .frame(width: 56, height: 56)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        VStack(alignment: .leading, spacing: 6) {
                            Text(status.jobName).font(.subheadline.weight(.medium)).lineLimit(1)
                            FarmProgressBar(value: status.progress ?? 0, tint: state == .paused ? .statusWarning : .accentTeal)
                            HStack {
                                Text("\(Int(status.progress ?? 0))%").monospacedDigit()
                                if let total = status.totalLayers, total > 0 {
                                    Text("· \(status.layerNum ?? 0)/\(total)").foregroundStyle(Color.textMuted)
                                }
                                Spacer()
                                if let r = status.remainingTime, r > 0 {
                                    Text(formatMinutes(r))
                                    Text(Date().addingTimeInterval(TimeInterval(r * 60)), format: .dateTime.hour().minute())
                                        .foregroundStyle(Color.textMuted)
                                }
                            }
                            .font(.caption.monospacedDigit())
                        }
                    }
                } else if let status, status.isConnected {
                    HStack(spacing: 14) {
                        TempLabel(symbol: "flame", value: status.temperature("nozzle"))
                        TempLabel(symbol: "square.stack.3d.down.forward", value: status.temperature("bed"))
                        if let c = status.temperature("chamber"), c > 0 { TempLabel(symbol: "thermometer.medium", value: c) }
                        Spacer()
                        if status.awaitingPlateClear == true { Pill(text: "Clear plate", tint: .statusFinished, systemImage: "tray.and.arrow.up") }
                    }
                    .font(.caption)
                }
                if let problem = status?.problems.first {
                    Label(problem.description ?? "Printer alert", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption).foregroundStyle(Color.statusError).lineLimit(2)
                }
            }
        }
    }
}

struct CompactPrinterRow: View {
    @EnvironmentObject private var farm: FarmStore
    let printer: Printer

    var body: some View {
        let status = farm.statuses[printer.id]
        let state = farm.state(printer.id)
        HStack(spacing: 10) {
            StateDot(state: state).frame(width: 14)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(printer.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text(printer.displayModel).font(.caption2).foregroundStyle(Color.textMuted)
                    ServerTag()
                }
                if let status, status.isPrinting {
                    Text(status.jobName).font(.caption).foregroundStyle(Color.textSecondary).lineLimit(1)
                    FarmProgressBar(value: status.progress ?? 0, tint: state == .paused ? .statusWarning : .accentTeal, height: 4)
                } else {
                    Text(status?.problems.first?.description ?? (status?.awaitingPlateClear == true ? "Clear plate" : state.label))
                        .font(.caption).foregroundStyle(state == .error ? Color.statusError : Color.textMuted).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if let status, status.isPrinting {
                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(Int(status.progress ?? 0))%").font(.subheadline.monospacedDigit().weight(.semibold))
                    if let r = status.remainingTime, r > 0 {
                        Text(formatMinutes(r)).font(.caption2.monospacedDigit()).foregroundStyle(Color.textMuted)
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}

struct StateDot: View {
    let state: FarmState
    @State private var pulse = false

    var body: some View {
        Circle()
            .fill(state.color)
            .frame(width: 9, height: 9)
            .opacity(state == .printing && pulse ? 0.45 : 1)
            .animation(state == .printing ? .easeInOut(duration: 1).repeatForever(autoreverses: true) : .default, value: pulse)
            .onAppear { pulse = true }
            .accessibilityLabel(state.label)
    }
}

struct TempLabel: View {
    let symbol: String
    let value: Double?

    var body: some View {
        if let value {
            Label("\(Int(value.rounded()))°", systemImage: symbol)
                .foregroundStyle(Color.textSecondary)
                .monospacedDigit()
        }
    }
}

struct EmptyStateCard: View {
    let title: String
    let message: String
    let symbol: String

    var body: some View {
        Card {
            VStack(spacing: 8) {
                Image(systemName: symbol).font(.title).foregroundStyle(Color.textMuted)
                Text(title).font(.headline)
                Text(message).font(.footnote).foregroundStyle(Color.textMuted).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
        }
    }
}
