import ActivityKit
import SwiftUI
import UIKit
import UserNotifications

/// Settings: the Bambuddy servers this phone is connected to, this phone's notifications, and
/// About. With no server yet, it opens straight onto connecting the first one.
struct SettingsView: View {
    var onSaved: () -> Void
    @EnvironmentObject private var push: PushManager
    @ObservedObject private var servers = ServerList.shared
    @State private var liveActivities = LiveActivityPrefs.enabled
    @State private var message: String?
    @State private var adding = false

    /// iPads that can't show Live Activities get no Lock Screen card switch.
    private var supportsLiveActivities: Bool {
        UIDevice.current.userInterfaceIdiom == .phone || ActivityAuthorizationInfo().areActivitiesEnabled
    }

    var body: some View {
        Form {
            if servers.servers.isEmpty {
                ServerConnectSections(existing: nil) { _ in onSaved() }
            } else {
                serversSection
            }
            notificationsSection
            aboutSection
        }
        .farmBackground()
        .navigationTitle("Settings")
        .scrollDismissesKeyboard(.interactively)
        .keyboardDoneButton(servers.servers.isEmpty)
        .navigationDestination(isPresented: $adding) {
            ServerConnectScreen(existing: nil) { _ in
                adding = false
                onSaved()
            }
        }
    }

    // MARK: Servers

    private var serversSection: some View {
        Section {
            ForEach(servers.servers) { server in
                NavigationLink {
                    ServerDetailView(serverID: server.id, onChanged: onSaved)
                } label: {
                    ServerStatusRow(server: server)
                }
            }
            .onMove { servers.move(fromOffsets: $0, toOffset: $1) }
            Button {
                adding = true
            } label: {
                Label("Add a server", systemImage: "plus.circle")
            }
        } header: {
            HStack {
                Text("Bambuddy servers")
                Spacer()
                if servers.isMultiServer { EditButton().font(.caption).textCase(nil) }
            }
        } footer: {
            if servers.isMultiServer {
                Text("The farm shows printers from every server. Queue, inventory, library and the other server screens show the server you pick at the top of each screen.")
            }
        }
    }

    // MARK: Notifications (this phone)

    private var notificationsSection: some View {
        Section {
            row("Notifications allowed", ok: push.authorization == .authorized,
                detail: push.authorization == .denied ? "Turn them on in iOS Settings → LayerPal." : nil)
            row("Connected to LayerPal push", ok: push.relayReady)
            ForEach(servers.servers) { server in
                let installed = ServerStore.current.webhookInstalled(for: server)
                row(servers.isMultiServer ? "Installed in \(server.name)" : "Installed in Bambuddy", ok: installed,
                    detail: installed ? nil : "Sign in to this server again, or add its webhook URL in Bambuddy → Settings → Notifications.")
            }
            if supportsLiveActivities {
                Toggle(isOn: $liveActivities) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Lock Screen print activity")
                        Text("One card for all active prints. Tap it once for details, again to open LayerPal.")
                            .font(.caption).foregroundStyle(Color.textMuted)
                    }
                }
                .onChange(of: liveActivities) { _, on in Task { await push.setLiveActivitiesEnabled(on) } }
                if liveActivities {
                    row("Live Activities allowed", ok: ActivityAuthorizationInfo().areActivitiesEnabled)
                }
            }
            if let error = push.lastError { Text(error).font(.caption).foregroundStyle(.red) }
            Button("Send test notification") {
                Task {
                    do { try await RelayClient.shared.sendTest(); message = "Test sent." }
                    catch { message = error.localizedDescription }
                }
            }
            .disabled(push.webhookURL == nil)
            if let message { Text(message).font(.callout).foregroundStyle(.secondary) }
        } header: {
            Text("Notifications")
        } footer: {
            Text("Bambuddy sends events to LayerPal's push service, which forwards them to this phone. Print and printer names pass through it; nothing is stored beyond what's needed to deliver them.")
        }
    }

    private var aboutSection: some View {
        Section {
            Link("Privacy policy", destination: URL(string: "https://layerpal.campanale.me/privacy")!)
            Link("Help and support", destination: URL(string: "https://layerpal.campanale.me/support")!)
            Link("Source code", destination: URL(string: "https://github.com/pcamp96/layerpal")!)
        } header: {
            Text("About")
        } footer: {
            // In the footer, not pinned to the screen: pinned, it rode up with the keyboard over the connect form.
            VStack(alignment: .leading, spacing: 8) {
                Text("LayerPal is an independent app. It isn't affiliated with Bambuddy or Bambu Lab.")
                Text("LayerPal \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""))")
                    .font(.caption2).foregroundStyle(Color.textMuted)
            }
        }
    }

    private func row(_ title: String, ok: Bool, detail: String? = nil) -> some View {
        StatusRow(title: title, ok: ok, detail: detail)
    }
}

/// A checkmark row: green when done, with a hint when it isn't.
struct StatusRow: View {
    let title: String
    let ok: Bool
    var detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(title, systemImage: ok ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(ok ? .green : .secondary)
            if let detail, !ok { Text(detail).font(.caption).foregroundStyle(.secondary) }
        }
    }
}

// MARK: - One server

/// One server's page: how it's doing, its printers, its name, notifications, and signing in again or
/// removing it.
struct ServerDetailView: View {
    let serverID: UUID
    var onChanged: () -> Void
    @ObservedObject private var servers = ServerList.shared
    @EnvironmentObject private var hub: FarmHub
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var confirmRemove = false
    @State private var reconnecting = false
    @State private var copied = false

    private var server: ServerProfile? { servers.server(serverID) }

    var body: some View {
        Form {
            if let server {
                let store = hub.store(serverID)
                Section {
                    LabeledContent("Status") {
                        HStack(spacing: 6) {
                            Circle().fill(store?.statusColor ?? .gray).frame(width: 8, height: 8)
                            Text(store?.statusLine ?? "Connecting…")
                        }
                    }
                    if let version = store?.serverVersion { LabeledContent("Bambuddy", value: version) }
                    LabeledContent("Address", value: server.url.host() ?? server.url.absoluteString)
                }

                if let store, !store.activePrinters.isEmpty {
                    Section {
                        ForEach(store.activePrinters) { printer in
                            NavigationLink {
                                PrinterDetailView(printerId: printer.id).printerScope(store)
                            } label: {
                                let state = store.state(printer.id)
                                HStack(spacing: 10) {
                                    Circle().fill(state.color).frame(width: 8, height: 8)
                                    Text(printer.name)
                                    Spacer()
                                    Text(state.label).font(.caption).foregroundStyle(Color.textMuted)
                                }
                            }
                        }
                    } header: {
                        Text("Printers")
                    }
                }

                Section {
                    TextField("Name", text: $name)
                        .submitLabel(.done)
                        .onSubmit { servers.rename(serverID, to: name) }
                } header: {
                    Text("Name")
                } footer: {
                    Text("The name shows on this server's printers in the farm.")
                }

                if servers.isMultiServer {
                    Section {
                        if server.id == servers.active?.id {
                            Label("Queue, inventory and the other server screens show this server", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        } else {
                            Button("Show this server in queue, inventory and more") {
                                servers.setActive(server.id)
                                onChanged()
                            }
                        }
                    }
                }

                Section {
                    StatusRow(title: "Installed in this Bambuddy", ok: ServerStore.current.webhookInstalled(for: server),
                              detail: "Sign in again below, or add the webhook URL in Bambuddy → Settings → Notifications.")
                    if let webhook = ServerConfig.webhookURL(for: server) {
                        Button(copied ? "Copied" : "Copy this server's webhook URL") {
                            UIPasteboard.general.url = webhook
                            copied = true
                        }
                    }
                } header: {
                    Text("Notifications")
                }

                Section {
                    Button("Sign in again or change address") { reconnecting = true }
                    Button("Remove server", role: .destructive) { confirmRemove = true }
                } footer: {
                    Text("Removing a server deletes LayerPal's key for it from this phone. Its print history, queue and spools stay on the server.")
                }
            }
        }
        .farmBackground()
        .navigationTitle(server?.name ?? "Server")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { name = server?.name ?? "" }
        .onDisappear { servers.rename(serverID, to: name) }
        .navigationDestination(isPresented: $reconnecting) {
            if let server {
                ServerConnectScreen(existing: server) { _ in
                    reconnecting = false
                    onChanged()
                }
            }
        }
        .confirmationDialog("Remove \(server?.name ?? "this server")?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove", role: .destructive) { remove() }
        } message: {
            Text("LayerPal stops showing its printers. If its notifications keep arriving, delete the LayerPal webhook in that Bambuddy under Settings → Notifications.")
        }
    }

    private func remove() {
        guard let server else { return }
        let webhook = ServerConfig.webhookURL(for: server)
        let client = APIClient(server: server)
        Task {
            // Best effort while the key still exists: the key may not be allowed to edit notifications.
            if let webhook { try? await client.removeWebhook(webhookURL: webhook, deviceName: UIDevice.current.name) }
            await PushManager.shared.relayServers.remove(server)
            servers.remove(server.id)
            onChanged()
        }
        dismiss()
    }
}

// MARK: - Connecting a server

/// The connect flow on its own screen: adding a server, or signing in to one again.
struct ServerConnectScreen: View {
    let existing: ServerProfile?
    var onConnected: (ServerProfile) -> Void

    var body: some View {
        Form {
            ServerConnectSections(existing: existing, onConnected: onConnected)
        }
        .farmBackground()
        .navigationTitle(existing == nil ? "Add a server" : "Sign in again")
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .keyboardDoneButton()
    }
}

extension View {
    /// A Done button above the keyboard. Goes on the whole Form: a Form copies modifiers on a Group
    /// or Section onto each row, and every copy adds another Done button.
    func keyboardDoneButton(_ shown: Bool = true) -> some View {
        toolbar {
            if shown {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    }
                }
            }
        }
    }
}

/// "Add a server" in a sheet, for the farm and the server menu (Settings pushes the same screen).
struct AddServerSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ServerConnectScreen(existing: nil) { _ in
                dismiss()
                FarmHub.shared.reconnectAll()
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

/// Connect to a Bambuddy server once. LayerPal signs in, creates its own API key, installs this
/// phone's notification webhook in that server, then forgets the password.
struct ServerConnectSections: View {
    let existing: ServerProfile?
    var onConnected: (ServerProfile) -> Void
    @EnvironmentObject private var push: PushManager
    @ObservedObject private var servers = ServerList.shared

    @State private var url = ""
    @State private var name = ""
    @State private var username = ""
    @State private var password = ""
    @StateObject private var twoFA = TwoFactorFlow()
    @State private var useAPIKey = false
    @AppStorage("setup.allowControl") private var allowControl = true
    @State private var manualKey = ""
    @State private var busy = false
    @State private var message: String?
    @State private var loaded = false
    @FocusState private var focus: Field?

    private enum Field { case url, name, username, password, code, key }

    var body: some View {
        Group {
            Section {
                TextField("bambuddy.example.com", text: $url)
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focus, equals: .url)
                    .submitLabel(.next)
                    .onSubmit { focus = existing == nil && !servers.servers.isEmpty ? .name : (useAPIKey ? .key : .username) }
                if existing == nil, !servers.servers.isEmpty {
                    TextField("Name, like Home or Work", text: $name)
                        .textInputAutocapitalization(.words)
                        .focused($focus, equals: .name)
                        .submitLabel(.next)
                        .onSubmit { focus = useAPIKey ? .key : .username }
                }
            } header: {
                Text("Bambuddy server")
            } footer: {
                Text("Use an address your phone can reach away from home, like your own domain or Tailscale.")
            }

            Section {
                if useAPIKey {
                    SecureField("API key (bb_…)", text: $manualKey)
                        .focused($focus, equals: .key)
                        .submitLabel(.go)
                        .onSubmit(connect)
                } else if twoFA.isActive {
                    TwoFactorFields(flow: twoFA, server: normalizedURL) { message = $0 }
                } else {
                    TextField("Username", text: $username)
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focus, equals: .username)
                        .submitLabel(.next)
                        .onSubmit { focus = .password }
                    SecureField("Password", text: $password)
                        .textContentType(.password)
                        .focused($focus, equals: .password)
                        .submitLabel(.go)
                        .onSubmit(connect)
                }
                if !useAPIKey, !twoFA.isActive {
                    Toggle("Allow controlling printers and the queue", isOn: $allowControl)
                }
                Button(action: connect) {
                    HStack {
                        Text(twoFA.isActive ? "Verify" : "Connect")
                        if busy { Spacer(); ProgressView() }
                    }
                }
                .disabled(busy || normalizedURL == nil || (twoFA.isActive && !twoFA.canSubmit))
                if twoFA.isActive {
                    Button("Start over") { twoFA.reset(); message = nil }.disabled(busy)
                }
                if let message { Text(message).font(.callout).foregroundStyle(.secondary) }
            } header: {
                Text(useAPIKey ? "API key" : "Sign in")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text(useAPIKey
                        ? "With an API key, LayerPal can read your printers but can't set up notifications for you. You'll paste the webhook URL into Bambuddy yourself."
                        : "LayerPal signs in once to create its own key and turn on notifications. Your password isn't saved. Leave it blank if Bambuddy's login is off.")
                    Button(useAPIKey ? "Sign in instead" : "Use an API key instead") {
                        useAPIKey.toggle()
                        twoFA.reset()
                        message = nil
                    }
                    .font(.footnote)
                }
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            url = existing?.url.absoluteString ?? ""
        }
    }

    private var normalizedURL: URL? {
        var text = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if !text.contains("://") { text = "https://" + text }
        if !text.hasSuffix("/") { text += "/" }
        guard let parsed = URL(string: text), parsed.host() != nil else { return nil }
        return parsed
    }

    /// Saves the server being connected: the one being signed in to again, or a new one.
    private func saveServer(_ url: URL) -> ServerProfile {
        if var profile = existing.flatMap({ servers.server($0.id) }) {
            if profile.url != url {
                if profile.name == ServerProfile.defaultName(for: profile.url) { profile.name = ServerProfile.defaultName(for: url) }
                profile.url = url
                servers.update(profile)
            }
            return profile
        }
        let typed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return servers.add(name: typed.isEmpty ? ServerProfile.defaultName(for: url) : String(typed.prefix(40)), url: url)
    }

    private func connect() {
        guard let server = normalizedURL else { return }
        if existing == nil, servers.servers.contains(where: { $0.url == server }) {
            message = "That server is already in LayerPal. Open it in Settings to sign in again."
            return
        }
        focus = nil
        busy = true
        message = nil
        Task {
            defer { busy = false }
            do {
                var bearer: String?
                var canInstall = false
                var key: String?

                if useAPIKey {
                    key = manualKey
                } else if let pending = twoFA.preAuthToken {
                    bearer = try await APIClient.shared.verifyTwoFactor(server: server, preAuthToken: pending, code: twoFA.trimmedCode,
                                                                        method: twoFA.method.rawValue)
                    twoFA.reset()
                } else if try await APIClient.shared.authStatus(server: server).authEnabled {
                    let result = try await APIClient.shared.login(server: server, username: username, password: password)
                    if result.requires2fa == true, let pre = result.preAuthToken {
                        twoFA.begin(preAuthToken: pre, methods: result.twoFaMethods)
                        password = ""
                        message = nil
                        return
                    }
                    bearer = result.accessToken
                } else {
                    canInstall = true // login is off; Bambuddy accepts setup calls without auth
                }

                if let bearer {
                    key = try await APIClient.shared.createAppKey(server: server, bearer: bearer,
                                                                  deviceName: UIDevice.current.name,
                                                                  allowControl: allowControl)
                    canInstall = true
                }
                password = ""

                // Check the server answers with this key before saving anything.
                let printers = try await APIClient.shared.verifyAccess(server: server, apiKey: key)
                let store = ServerStore.current
                let profile = saveServer(server)
                store.setAPIKey(key, for: profile.id)
                let client = APIClient(server: profile)
                onConnected(profile)

                guard await push.ensureWebhookURL() != nil, let webhook = ServerConfig.webhookURL(for: profile) else {
                    message = "Connected (\(printers.count) printer\(printers.count == 1 ? "" : "s")). Allow notifications to finish setup."
                    return
                }
                if canInstall {
                    try await client.installWebhook(server: server, bearer: bearer, webhookURL: webhook,
                                                    deviceName: UIDevice.current.name)
                    store.setWebhookInstalledFor(server.absoluteString, for: profile.id)
                    // This phone's provider now posts to the URL that names this server.
                    if store.legacyWebhookServerID == profile.id { store.legacyWebhookServerID = nil }
                    // A separate read-only key lets the relay keep the Lock Screen card current.
                    if !push.relayServers.canCheck(profile) {
                        // An older relay, already checking another server: don't make a key nothing uses.
                    } else if let bearer {
                        let relayKey = try await APIClient.shared.createAppKey(
                            server: server, bearer: bearer, deviceName: "relay · " + UIDevice.current.name, allowControl: false)
                        await push.relayServers.setPollCredentials(for: profile, apiKey: relayKey)
                    } else {
                        await push.relayServers.setPollCredentials(for: profile, apiKey: RelayClient.noAuth)
                    }
                    message = "All set. \(printers.count) printer\(printers.count == 1 ? "" : "s") found, notifications on."
                } else {
                    message = "Connected. Copy this server's webhook URL from Settings into Bambuddy → Settings → Notifications → Webhook."
                }
            } catch {
                if TwoFactorFlow.isExpired(error) {
                    twoFA.reset()
                    message = "Sign-in timed out. Enter your password again."
                } else {
                    message = twoFA.isActive ? AdminError.friendly(error) : error.localizedDescription
                }
            }
        }
    }
}
