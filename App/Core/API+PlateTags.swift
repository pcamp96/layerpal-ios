import Foundation

/// Plate tags (LayerPal server): QR/NFC sticker links that release a printer's plate-clear gate.
extension APIClient {
    /// Checks a scanned link against this server. 404 means the tag is for another server,
    /// was replaced, or was turned off.
    func plateTagInfo(_ link: PlateTagLink) async throws -> PlateTagInfo {
        try await get("plate/\(link.printerId)/\(link.token)", query: [URLQueryItem(name: "format", value: "json")])
    }

    func plateTag(_ printerId: Int) async throws -> PlateTag { try await get("printers/\(printerId)/plate-tag") }

    /// Turns the tag on (returns the existing one if it's on); `rotate` replaces the link.
    func createPlateTag(_ printerId: Int, rotate: Bool = false) async throws -> PlateTag {
        let query = rotate ? [URLQueryItem(name: "rotate", value: "true")] : []
        return try decoder().decode(PlateTag.self, from: try await request("printers/\(printerId)/plate-tag", method: "POST", query: query))
    }

    func deletePlateTag(_ printerId: Int) async throws -> PlateTag {
        try decoder().decode(PlateTag.self, from: try await request("printers/\(printerId)/plate-tag", method: "DELETE"))
    }
}
