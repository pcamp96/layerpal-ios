import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

/// A printer's plate tag: the QR code to print and stick on it, and the same link written to an
/// NFC sticker. Scanning or tapping it (with LayerPal, or any phone camera) releases the printer's
/// plate-clear gate after a confirmation. Needs printers:update, since a tag lets anyone holding
/// the sticker clear this printer's plate.
struct PlateTagView: View {
    let printerId: Int
    let printerName: String

    private enum Load: Equatable { case loading, loaded(PlateTag), unsupported, failed(String) }

    @State private var load = Load.loading
    @State private var busy = false
    @State private var note: String?
    @State private var errorMessage: String?
    @State private var confirmReplace = false
    @State private var confirmOff = false
    @State private var nfc = PlateTagNFC()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                switch load {
                case .loading:
                    ProgressView().frame(maxWidth: .infinity, minHeight: 200)
                case .unsupported:
                    EmptyStateCard(title: "Plate tags need the LayerPal server",
                                   message: "Your Bambuddy server doesn't have plate tags. They're in the LayerPal server image (ghcr.io/pcamp96/layerpal).",
                                   symbol: "qrcode")
                case let .failed(text):
                    EmptyStateCard(title: "Couldn't load the plate tag", message: text, symbol: "exclamationmark.triangle")
                case let .loaded(tag):
                    if tag.enabled, let link = tag.url, let url = URL(string: link) {
                        enabledContent(tag, url)
                    } else {
                        disabledContent
                    }
                }
                if let note {
                    Text(note).font(.footnote).foregroundStyle(Color.accentTeal)
                }
                if let errorMessage {
                    Text(errorMessage).font(.footnote).foregroundStyle(Color.statusError)
                }
            }
            .padding()
        }
        .background(Color.bgPrimary)
        .navigationTitle("Plate tag")
        .navigationBarTitleDisplayMode(.inline)
        .task { await refresh() }
        .confirmationDialog("Replace the link?", isPresented: $confirmReplace, titleVisibility: .visible) {
            Button("Replace link", role: .destructive) { change { try await APIClient.shared.createPlateTag(printerId, rotate: true) } }
        } message: {
            Text("Stickers already on \(printerName) stop working. Print or write a new one.")
        }
        .confirmationDialog("Turn off the plate tag?", isPresented: $confirmOff, titleVisibility: .visible) {
            Button("Turn off", role: .destructive) { change { try await APIClient.shared.deletePlateTag(printerId) } }
        } message: {
            Text("Every sticker for \(printerName) stops working.")
        }
    }

    // MARK: Content

    private var disabledContent: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                Label("No plate tag yet", systemImage: "qrcode").font(.headline)
                Text(explainer).font(.subheadline).foregroundStyle(Color.textSecondary)
                Button {
                    change { try await APIClient.shared.createPlateTag(printerId) }
                } label: {
                    Text("Set up plate tag").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).tint(.accentTeal).controlSize(.large)
                .disabled(busy)
            }
        }
    }

    @ViewBuilder private func enabledContent(_ tag: PlateTag, _ url: URL) -> some View {
        let label = PlateTagLabel.render(url: url, name: tag.printerName, location: tag.location)
        Card {
            VStack(spacing: 12) {
                if let label {
                    Image(uiImage: label)
                        .resizable().interpolation(.none).scaledToFit()
                        .frame(maxWidth: 280)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .accessibilityLabel("Plate tag QR code for \(tag.printerName)")
                }
                Text(explainer).font(.footnote).foregroundStyle(Color.textMuted).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
        }
        VStack(spacing: 10) {
            if let label {
                ShareLink(item: Image(uiImage: label),
                          preview: SharePreview("Plate tag for \(tag.printerName)", image: Image(uiImage: label))) {
                    Label("Print or share label", systemImage: "printer").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).tint(.accentTeal).controlSize(.large)
            }
            if PlateTagNFC.isAvailable {
                Button { writeNFC(url) } label: {
                    Label("Write to NFC sticker", systemImage: "wave.3.right").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered).controlSize(.large)
                .disabled(busy)
            }
            Button { UIPasteboard.general.string = url.absoluteString; note = "Link copied." } label: {
                Label("Copy link", systemImage: "doc.on.doc").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered).controlSize(.large)
        }
        Card {
            VStack(alignment: .leading, spacing: 10) {
                Text(url.absoluteString).font(.caption.monospaced()).foregroundStyle(Color.textMuted).textSelection(.enabled)
                HStack {
                    Button("Replace link") { confirmReplace = true }.disabled(busy)
                    Spacer()
                    Button("Turn off", role: .destructive) { confirmOff = true }.disabled(busy)
                }
                .font(.subheadline)
            }
        }
    }

    private var explainer: String {
        "Stick this on \(printerName). When a print is done, scan it with LayerPal's Clear plates scanner or any phone camera, or tap the NFC sticker, then confirm the plate is clear so the next queued print can start. Anyone who has the sticker and can reach your server can clear this printer's plate."
    }

    // MARK: Actions

    private func refresh() async {
        do {
            load = .loaded(try await APIClient.shared.plateTag(printerId))
        } catch APIError.http(404, _) {
            load = .unsupported
        } catch {
            load = .failed(FriendlyError.message(error))
        }
    }

    private func change(_ action: @escaping () async throws -> PlateTag) {
        busy = true
        errorMessage = nil
        note = nil
        Task {
            defer { busy = false }
            do {
                load = .loaded(try await action())
            } catch {
                errorMessage = FriendlyError.message(error)
            }
        }
    }

    private func writeNFC(_ url: URL) {
        errorMessage = nil
        note = nil
        nfc.write(url, printerName: printerName) { outcome in
            switch outcome {
            case .wrote:
                InventoryHaptics.success()
                note = "NFC sticker written. Stick it on \(printerName)."
            case let .failed(text):
                errorMessage = text
            case .read, .cancelled:
                break
            }
        }
    }
}

/// The printable label: the QR code with the printer's name under it, white on any theme so it
/// prints and scans the same.
enum PlateTagLabel {
    static func render(url: URL, name: String, location: String?) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(url.absoluteString.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let qrSide: CGFloat = 600
        let scale = qrSide / output.extent.width
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let cg = CIContext().createCGImage(scaled, from: scaled.extent) else { return nil }

        let margin: CGFloat = 48
        let size = CGSize(width: qrSide + margin * 2, height: qrSide + margin * 2 + 150)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            context.cgContext.interpolationQuality = .none
            UIImage(cgImage: cg).draw(in: CGRect(x: margin, y: margin, width: qrSide, height: qrSide))

            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .center
            paragraph.lineBreakMode = .byTruncatingTail
            let title: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 46, weight: .bold), .foregroundColor: UIColor.black, .paragraphStyle: paragraph,
            ]
            let sub: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 28, weight: .regular), .foregroundColor: UIColor.darkGray, .paragraphStyle: paragraph,
            ]
            let width = size.width - margin * 2
            (name as NSString).draw(in: CGRect(x: margin, y: margin + qrSide + 12, width: width, height: 56), withAttributes: title)
            let line = [location, "Scan or tap when the plate is clear"].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
            (line as NSString).draw(in: CGRect(x: margin, y: margin + qrSide + 74, width: width, height: 40), withAttributes: sub)
        }
    }
}
