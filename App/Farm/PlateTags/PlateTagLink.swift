import Foundation

/// A plate tag: the link on a printer's QR or NFC sticker that releases its plate-clear gate
/// (LayerPal server, `backend/app/api/routes/plate_tags.py`). Its path is
/// `/api/v1/plate/{printer_id}/{token}`; the host is whatever the server's external URL was when
/// the tag was made, so only the id and token are read, and the app checks them against its own
/// server before it asks anything.
struct PlateTagLink: Equatable {
    let printerId: Int
    let token: String

    /// Nil for anything that isn't a plate tag link, so the scanner keeps going.
    /// Accepts http(s) URLs with the plate path anywhere under a prefix (a reverse proxy
    /// serving the server from a sub-path) and a trailing slash or query.
    static func parse(_ raw: String) -> PlateTagLink? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: text),
              let scheme = components.scheme?.lowercased(), scheme == "https" || scheme == "http",
              components.host?.isEmpty == false else { return nil }
        let parts = components.path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        guard parts.count >= 5 else { return nil }
        // The last five segments must be api/v1/plate/{id}/{token}.
        let tail = Array(parts.suffix(5))
        guard tail[0] == "api", tail[1] == "v1", tail[2] == "plate" else { return nil }
        guard tail[3].allSatisfy({ $0.isASCII && $0.isNumber }), let id = Int(tail[3]), id > 0 else { return nil }
        let token = tail[4]
        guard (16 ... 128).contains(token.count),
              token.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
        return PlateTagLink(printerId: id, token: token)
    }

    /// URL-safe base64, as Python's `secrets.token_urlsafe` emits.
    private static let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")
}

/// What the server says about a scanned tag (`GET /plate/{id}/{token}?format=json`).
struct PlateTagInfo: Decodable, Equatable {
    let printerId: Int
    let printerName: String
    let location: String?
    let state: String?
    let awaitingPlateClear: Bool
}

/// A printer's tag as managed from the app (`/printers/{id}/plate-tag`, printers:update).
struct PlateTag: Decodable, Equatable {
    let printerId: Int
    let printerName: String
    let location: String?
    let enabled: Bool
    let url: String?
}
