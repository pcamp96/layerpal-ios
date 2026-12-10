import AVFoundation
import SwiftUI
import UIKit
import VisionKit

/// Walk the farm and clear plates: scan a printer's plate tag QR code (or tap its NFC sticker),
/// confirm, and the next queued print can start. Stays open so a whole row can be done in one go.
/// The tag is checked against this app's own server, and the clear goes through the signed-in
/// account, so its printers:clear_plate permission and printer scope apply.
struct ClearPlateScanView: View {
    @EnvironmentObject private var farm: FarmStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    private enum Camera { case checking, ready, denied, unsupported, unavailable }

    private struct Cleared: Identifiable {
        let id = UUID()
        let name: String
        let at: Date
    }

    @State private var camera = Camera.checking
    @State private var busy = false
    @State private var message: String?
    @State private var messageIsError = false
    @State private var pending: PlateTagInfo?
    @State private var cleared: [Cleared] = []
    @State private var nfc = PlateTagNFC()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    scanner
                        .frame(maxWidth: .infinity)
                        .frame(height: 340)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    VStack(spacing: 6) {
                        Text("Point the camera at a printer's plate tag, or tap its NFC sticker.")
                            .font(.footnote).foregroundStyle(Color.textMuted).multilineTextAlignment(.center)
                        if let message {
                            Text(message).font(.footnote.weight(.medium))
                                .foregroundStyle(messageIsError ? Color.statusError : Color.accentTeal)
                                .multilineTextAlignment(.center)
                        }
                    }
                    if PlateTagNFC.isAvailable {
                        Button { readNFC() } label: {
                            Label("Tap an NFC sticker", systemImage: "wave.3.right")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent).tint(.accentTeal).controlSize(.large)
                        .disabled(busy)
                    }
                    if !cleared.isEmpty { clearedList }
                }
                .padding()
            }
            .background(Color.bgPrimary)
            .navigationTitle("Clear plates")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task { await prepare() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active, camera == .denied || camera == .unavailable { Task { await prepare() } }
            }
            .alert(pending.map { "Clear the plate on \($0.printerName)?" } ?? "",
                   isPresented: Binding(get: { pending != nil }, set: { if !$0 { cancel() } }),
                   presenting: pending) { info in
                Button("Cancel", role: .cancel) { cancel() }
                Button("Plate is clear") { clear(info) }
            } message: { info in
                Text([info.location, "Make sure the build plate is empty and back in place. The next queued print may start right away."]
                    .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n\n"))
            }
        }
    }

    // MARK: Pieces

    @ViewBuilder private var scanner: some View {
        switch camera {
        case .checking:
            ZStack { Color.bgRaised; ProgressView() }
        case .ready:
            ZStack {
                QRScannerView(onScan: handle, onUnavailable: { camera = .unavailable })
                if busy { Color.black.opacity(0.35); ProgressView().tint(.white) }
            }
        case .denied:
            unavailable("Camera access is off", "camera.fill",
                        "Allow LayerPal to use the camera in Settings to scan plate tags.") {
                Button("Open Settings") { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }
            }
        case .unsupported:
            unavailable("Can't scan on this device", "qrcode.viewfinder",
                        PlateTagNFC.isAvailable ? "Tap the printer's NFC sticker instead." : "This device can't read codes with the camera.") { EmptyView() }
        case .unavailable:
            unavailable("Camera unavailable", "camera.fill", "The camera is in use or restricted. Try again in a moment.") {
                Button("Try again") { Task { await prepare() } }
            }
        }
    }

    private func unavailable<Actions: View>(_ title: String, _ icon: String, _ text: String, @ViewBuilder actions: () -> Actions) -> some View {
        ZStack {
            Color.bgRaised
            ContentUnavailableView { Label(title, systemImage: icon) } description: { Text(text) } actions: { actions() }
        }
    }

    private var clearedList: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                Text("Cleared").font(.subheadline.weight(.semibold))
                ForEach(cleared.reversed()) { item in
                    HStack {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentTeal)
                        Text(item.name).font(.subheadline)
                        Spacer()
                        Text(item.at, style: .time).font(.caption).foregroundStyle(Color.textMuted)
                    }
                }
            }
        }
    }

    // MARK: Flow

    private func prepare() async {
        camera = .checking
        guard DataScannerViewController.isSupported else { camera = .unsupported; return }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: break
        case .notDetermined:
            guard await AVCaptureDevice.requestAccess(for: .video) else { camera = .denied; return }
        default:
            camera = .denied
            return
        }
        camera = DataScannerViewController.isAvailable ? .ready : .unavailable
    }

    private func readNFC() {
        nfc.read { outcome in
            switch outcome {
            case let .read(payload): handle(payload)
            case let .failed(text): show(text, error: true)
            case .wrote, .cancelled: break
            }
        }
    }

    private func handle(_ payload: String) {
        guard !busy, pending == nil else { return }
        guard let link = PlateTagLink.parse(payload) else {
            show("That isn't a plate tag.", error: true)
            return
        }
        busy = true
        Task {
            defer { busy = false }
            do {
                let info = try await APIClient.shared.plateTagInfo(link)
                if info.awaitingPlateClear {
                    message = nil
                    pending = info
                } else {
                    show("\(info.printerName) isn't waiting for its plate to be cleared.", error: false)
                }
            } catch APIError.http(404, _) {
                show("This tag isn't for your server, or it was replaced. Make a new one from the printer's Plate tag screen.", error: true)
            } catch {
                show(FriendlyError.message(error), error: true)
            }
        }
    }

    private func clear(_ info: PlateTagInfo) {
        pending = nil
        busy = true
        Task {
            defer { busy = false }
            do {
                try await APIClient.shared.clearPlate(info.printerId)
                InventoryHaptics.success()
                cleared.append(Cleared(name: info.printerName, at: Date()))
                show("Plate cleared on \(info.printerName).", error: false)
                await farm.refresh()
            } catch APIError.http(400, _) {
                show("\(info.printerName) isn't waiting for its plate to be cleared. Someone may have cleared it already.", error: false)
            } catch {
                show(FriendlyError.message(error), error: true)
            }
        }
    }

    private func cancel() {
        pending = nil
    }

    private func show(_ text: String, error: Bool) {
        message = text
        messageIsError = error
        if error { InventoryHaptics.error() }
    }
}
