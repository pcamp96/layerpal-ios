import UserNotifications

/// Downloads the camera snapshot / finish photo Bambuddy references in the
/// push and attaches it, so the notification shows the actual print.
final class NotificationService: UNNotificationServiceExtension {
    private var contentHandler: ((UNNotificationContent) -> Void)?
    private var content: UNMutableNotificationContent?

    override func didReceive(_ request: UNNotificationRequest,
                             withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void) {
        self.contentHandler = contentHandler
        let content = (request.content.mutableCopy() as? UNMutableNotificationContent) ?? UNMutableNotificationContent()
        self.content = content

        let info = content.userInfo["bambuddy"] as? [String: Any]
        // A phone that hasn't opened the app since the multi-server update still has its one server.
        let store = ServerStore.current
        store.migrateIfNeeded()
        // The relay says which server sent the event (absent from older relays and webhooks).
        let sender = (info?["server_key"] as? String).flatMap(store.profile(key:))
        // Bambuddy sends a relative path ("/api/v1/archives/…") when its External URL
        // setting is empty, so resolve against the sending server's address.
        guard let raw = info?["image_url"] as? String,
              var url = URL(string: raw, relativeTo: (sender ?? store.active)?.url)?.absoluteURL,
              url.host() != nil else {
            contentHandler(content)
            return
        }
        // Only ever send a server its own key. An absolute URL that isn't one of ours gets none.
        let server = sender.flatMap { url.absoluteString.hasPrefix($0.url.absoluteString) ? $0 : nil }
            ?? store.profile(matching: url)

        Task {
            // Snapshot URLs arrive with a token; archive photo URLs need one.
            if !raw.contains("token="), let server, let token = await MediaTokenCache.shared.token(for: server) {
                url.append(queryItems: [URLQueryItem(name: "token", value: token)])
            }
            var request = URLRequest(url: url, timeoutInterval: 20)
            if let server { store.authorize(&request, for: server) }
            if let result = try? await URLSession.shared.download(for: request),
               (result.1 as? HTTPURLResponse)?.statusCode == 200 {
                let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".jpg")
                try? FileManager.default.moveItem(at: result.0, to: file)
                if let attachment = try? UNNotificationAttachment(identifier: "photo", url: file) {
                    content.attachments = [attachment]
                }
            }
            contentHandler(content)
        }
    }

    override func serviceExtensionTimeWillExpire() {
        if let contentHandler, let content { contentHandler(content) }
    }
}
