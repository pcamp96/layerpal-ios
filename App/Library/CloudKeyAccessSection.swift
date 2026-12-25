import SwiftUI

/// Shown instead of "no Bambu Cloud sign-in" when the real reason is this app's key: Bambuddy only
/// shares the account's sign-in with keys that have cloud access, and the app makes its key without
/// it. Changing a key needs an admin session, so the screen adds `.adminActions(runner)`
/// for the sign-in sheet; `onAllowed` runs once the key has cloud access, to load the screen again.
struct CloudKeyAccessSection: View {
    @ObservedObject var runner: AdminActionRunner
    var onAllowed: () async -> Void

    var body: some View {
        Section {
            Label("This app isn't allowed to use Bambuddy's Bambu Cloud sign-in yet, so Bambuddy answers as if there were none.",
                  systemImage: "exclamationmark.triangle.fill")
                .font(.footnote).foregroundStyle(Color.statusWarning)
            Button {
                runner.run {
                    try await AdminSession.shared.perform { try await APIClient.shared.allowCloudForAppKey(bearer: $0) }
                    await onAllowed()
                }
            } label: {
                HStack {
                    Label("Allow Bambu Cloud for this app", systemImage: "cloud")
                    Spacer()
                    if runner.busy { ProgressView() }
                }
            }
            .disabled(runner.busy)
            if let error = runner.error { Text(error).font(.footnote).foregroundStyle(Color.statusError) }
        } footer: {
            Text("This changes the app's key on the server and needs a Bambuddy admin sign-in.")
        }
    }
}
