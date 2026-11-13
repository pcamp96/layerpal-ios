import Foundation

/// The spool a scanned label names. A Bambuddy label (`…/inventory?spool=42`) carries the id
/// of whichever inventory Bambuddy printed it from, built-in or Spoolman. Spoolman's own labels
/// carry a Spoolman id: `web+spoolman:s-42`, or `…/spool/show/42` when Spoolman prints URLs.
struct ScannedSpool: Equatable {
    enum Source: Equatable { case bambuddy, spoolman }
    let source: Source
    let id: Int
}

/// Reads spool label QR codes the way Bambuddy 1.3.0's "Assign by QR" does
/// (`frontend/src/utils/qrAssignTarget.ts`: `parseSpoolQr`, `scannedSpoolId`).
enum SpoolQR {
    /// Returns nil for anything that isn't a spool label, including 0, negatives and other QR
    /// codes, so the scanner keeps going instead of acting on it.
    ///
    /// A payload marked as Spoolman's (its scheme, or a /spool/show/ path) is read as a Spoolman
    /// label or not at all: `web+spoolman:s-x?spool=5` is not Bambuddy spool 5. A Bambuddy label
    /// is the deep link the label printer emits (any host or scheme), a bare query fragment
    /// (`?spool=42` / `spool=42`), or a bare number.
    static func parse(_ raw: String) -> ScannedSpool? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return nil }

        if text.range(of: "web+spoolman:", options: [.anchored, .caseInsensitive]) != nil {
            return positiveId(capture(#"^web\+spoolman:s-(\d+)$"#, in: text, caseInsensitive: true)).map { ScannedSpool(source: .spoolman, id: $0) }
        }
        if text.range(of: "/spool/show/", options: .caseInsensitive) != nil {
            // Only a full URL is reduced to its path (as `new URL()` would); anything else is matched as written.
            let path = absoluteURL(text)?.path ?? text
            return positiveId(capture(#"/spool/show/(\d+)/?$"#, in: path, caseInsensitive: true)).map { ScannedSpool(source: .spoolman, id: $0) }
        }

        // The whole payload is digits.
        if isDigits(text) {
            return positiveId(text).map { ScannedSpool(source: .bambuddy, id: $0) }
        }

        // A real URL first (any host or scheme, extra parameters), then a query-style match
        // anywhere in the string, which also covers `spool` inside a hash-router fragment.
        var spoolParam = absoluteURL(text)?.queryItems?.first { $0.name == "spool" }?.value
        if spoolParam?.isEmpty != false {
            spoolParam = capture(#"(?:[?&]|\b)spool=(\d+)"#, in: text, caseInsensitive: false)
        }
        return positiveId(spoolParam).map { ScannedSpool(source: .bambuddy, id: $0) }
    }

    /// The id to assign in the inventory in use, or nil when the label belongs to one that isn't:
    /// a Spoolman label means nothing to the built-in inventory. A Bambuddy label is taken in
    /// either mode, as it carries the id of whichever inventory printed it.
    static func assignableId(_ spool: ScannedSpool, spoolman: Bool) -> Int? {
        spool.source == .spoolman && !spoolman ? nil : spool.id
    }

    // MARK: Helpers

    /// JavaScript's `Number.isSafeInteger` bound, so ids match what Bambuddy's web UI accepts.
    private static let maxSafeInteger = 9_007_199_254_740_991

    private static func isDigits(_ text: String) -> Bool {
        !text.isEmpty && text.unicodeScalars.allSatisfy { $0.value >= 48 && $0.value <= 57 }
    }

    private static func positiveId(_ text: String?) -> Int? {
        guard let text, isDigits(text), let n = Int(text), n > 0, n <= maxSafeInteger else { return nil }
        return n
    }

    /// Components for a string with a scheme; a relative string isn't a URL to the web UI either.
    private static func absoluteURL(_ text: String) -> URLComponents? {
        guard let components = URLComponents(string: text), components.scheme?.isEmpty == false else { return nil }
        return components
    }

    private static func capture(_ pattern: String, in text: String, caseInsensitive: Bool) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: caseInsensitive ? [.caseInsensitive] : []),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              match.numberOfRanges > 1, let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }
}

/// Does a spool fit the AMS slot it's going into? Bambuddy's material check before an assign
/// (`frontend/src/utils/assignMismatch.ts`, `findMaterialMismatch`). A profile-only difference
/// isn't asked about: Bambuddy pushes the spool's profile to the slot on every assign anyway.
struct MaterialMismatch: Equatable {
    enum Kind: Equatable { case material, partial, materialProfile, partialProfile }
    let kind: Kind
    let spoolMaterial: String
    let trayMaterial: String
    let spoolProfile: String?
    let trayProfile: String?

    /// `trayType`/`trayProfile` are what the printer reports in the slot (`tray_type`,
    /// `tray_sub_brands`); `spoolProfile` is the spool's slicer filament name or id. A slot
    /// reporting no material (empty, or a spool it can't identify) has nothing to mismatch.
    static func find(spoolMaterial: String?, spoolProfile: String?, trayType: String?, trayProfile: String?) -> MaterialMismatch? {
        let trayMaterial = trayType ?? ""
        if normalize(trayMaterial).isEmpty { return nil }
        let materialMatch = matchMaterial(spoolMaterial, trayMaterial)
        if materialMatch == .exact { return nil }

        let slotProfile = trayProfile?.isEmpty == false ? trayProfile! : trayMaterial
        let profileMatches = matchProfile(spoolProfile, slotProfile)
        let kind: Kind = switch (materialMatch, profileMatches) {
        case (.different, false): .materialProfile
        case (.partial, false): .partialProfile
        case (.different, true): .material
        default: .partial
        }
        return MaterialMismatch(kind: kind, spoolMaterial: spoolMaterial ?? "", trayMaterial: trayMaterial,
                                spoolProfile: spoolProfile?.isEmpty == false ? spoolProfile : nil,
                                trayProfile: slotProfile.isEmpty ? nil : slotProfile)
    }

    /// The confirm's text, worded as Bambuddy's.
    func message(slot: String) -> String {
        var text: String
        switch kind {
        case .material, .materialProfile:
            text = "The spool's material \"\(spoolMaterial)\" doesn't match the slot's material \"\(trayMaterial)\" in \(slot)."
        case .partial, .partialProfile:
            text = "The spool's material \"\(spoolMaterial)\" is similar to, but not exactly, \"\(trayMaterial)\" in \(slot)."
        }
        if kind == .materialProfile || kind == .partialProfile {
            text += "\n\nThe spool's profile \"\(spoolProfile ?? "Unknown")\" doesn't match the slot's profile \"\(trayProfile ?? "Unknown")\"."
        }
        return text + "\n\nThe AMS slot will be reconfigured to use the spool's profile."
    }

    private enum Match { case exact, partial, different }

    private static func normalize(_ value: String?) -> String {
        (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    /// Slicer profile names carry a printer/nozzle qualifier after `@`; the tray's is the bare name.
    private static func stripQualifier(_ value: String) -> String {
        String(value.split(separator: "@", maxSplits: 1, omittingEmptySubsequences: false).first ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func matchMaterial(_ spool: String?, _ tray: String?) -> Match {
        let s = normalize(spool), t = normalize(tray)
        if s.isEmpty || t.isEmpty { return .different }
        if s == t { return .exact }
        return t.contains(s) || s.contains(t) ? .partial : .different
    }

    private static func matchProfile(_ spool: String?, _ tray: String?) -> Bool {
        let s = stripQualifier(normalize(spool)), t = stripQualifier(normalize(tray))
        return !s.isEmpty && !t.isEmpty && s == t
    }
}
