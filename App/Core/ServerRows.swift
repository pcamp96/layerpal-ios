import SwiftUI

extension FarmStore {
    /// One line on how this server is doing, for server lists and the server page.
    var statusLine: String {
        switch connection {
        case .offline: return "Can't reach this server"
        case let .needsUpdate(version): return "Needs an update (Bambuddy \(version))"
        case .rejected: return "Sign in again"
        case .connecting where printers.isEmpty: return "Connecting…"
        default:
            let total = activePrinters.count
            var parts = [total == 1 ? "1 printer" : "\(total) printers"]
            let printing = count(.printing)
            if printing > 0 { parts.append("\(printing) printing") }
            let attention = needsAttention.count
            if attention > 0 { parts.append("\(attention) need\(attention == 1 ? "s" : "") you") }
            return parts.joined(separator: " · ")
        }
    }

    var statusColor: Color {
        switch connection {
        case .offline: .statusError
        case .needsUpdate, .rejected: .statusWarning
        case .connecting: .gray
        case .live, .polling: needsAttention.isEmpty ? .accentTeal : .statusError
        }
    }
}

/// A server in a list: its name, how it's doing, and whether it's the one the queue, inventory and
/// the other server screens show. Long-press to show it there or move it.
struct ServerStatusRow: View {
    let server: ServerProfile
    @EnvironmentObject private var hub: FarmHub
    @EnvironmentObject private var servers: ServerList

    private var isSelected: Bool { servers.isMultiServer && server.id == servers.active?.id }

    var body: some View {
        let store = hub.store(server.id)
        HStack(spacing: 12) {
            Image(systemName: "server.rack")
                .foregroundStyle(Color.accentTeal)
                .frame(width: 24)
                .overlay(alignment: .bottomTrailing) {
                    Circle().fill(store?.statusColor ?? .gray).frame(width: 8, height: 8).offset(x: 2, y: 3)
                }
            VStack(alignment: .leading, spacing: 2) {
                Text(server.name).font(.body.weight(.medium)).lineLimit(1)
                Text(store?.statusLine ?? "Connecting…").font(.caption).foregroundStyle(Color.textMuted).lineLimit(1)
            }
            Spacer(minLength: 8)
            if isSelected {
                Text("Selected").font(.caption.weight(.medium)).foregroundStyle(Color.accentTeal)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(isSelected ? "Selected" : "")
        .contextMenu { ServerMenuItems(serverID: server.id) }
    }
}

/// Long-press actions for a server wherever it's listed: show it on the per-server screens, or move it
/// up or down (the farm follows the same order).
struct ServerMenuItems: View {
    let serverID: UUID
    @EnvironmentObject private var servers: ServerList

    var body: some View {
        if servers.isMultiServer, let index = servers.servers.firstIndex(where: { $0.id == serverID }) {
            if servers.active?.id != serverID {
                Button { servers.setActive(serverID) } label: {
                    Label("Show in queue, inventory and more", systemImage: "checkmark.circle")
                }
            }
            if index > 0 {
                Button { withAnimation { servers.move(serverID, by: -1) } } label: { Label("Move up", systemImage: "arrow.up") }
            }
            if index < servers.servers.count - 1 {
                Button { withAnimation { servers.move(serverID, by: 1) } } label: { Label("Move down", systemImage: "arrow.down") }
            }
        }
    }
}

/// "Servers" over a server list, with Edit to drag them into order once there's more than one.
struct ServersHeader: View {
    @EnvironmentObject private var servers: ServerList

    var body: some View {
        HStack {
            Text("Servers")
            Spacer()
            if servers.isMultiServer { EditButton().font(.caption).textCase(nil) }
        }
    }
}
