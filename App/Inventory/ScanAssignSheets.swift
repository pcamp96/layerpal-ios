import AVFoundation
import SwiftUI
import UIKit
import VisionKit

// Assign by QR, as in Bambuddy's web UI: pick an AMS slot, then scan the spool's label.
// Spools without a Bambu RFID tag (Polymaker and the like) need this each time they move.

/// The slot a scanned spool goes into, with what the printer reports there for the material check.
struct ScanSlot: Identifiable, Hashable {
    let printerId: Int
    let amsId: Int
    let trayId: Int
    let title: String
    let trayType: String?
    let trayProfile: String?

    var id: String { "\(printerId)-\(amsId)-\(trayId)" }
}

/// From a printer's slot: scan a label and assign that spool to the slot.
struct ScanAssignSheet: View {
    let slot: ScanSlot
    @ObservedObject var store: InventoryStore
    let onDone: (String) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScanAssignView(slot: slot, store: store) { message in
                dismiss()
                onDone(message)
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

/// From the inventory: pick a printer, then a slot, then scan.
struct ScanAssignPickerSheet: View {
    @ObservedObject var store: InventoryStore
    let onDone: (String) -> Void

    @EnvironmentObject private var farm: FarmStore
    @Environment(\.dismiss) private var dismiss

    private var printers: [Printer] {
        farm.activePrinters.filter { farm.statuses[$0.id]?.isConnected == true }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        NavigationStack {
            List {
                if printers.isEmpty {
                    Text("No connected printers with an AMS.").foregroundStyle(Color.textMuted)
                }
                ForEach(printers) { printer in
                    let targets = SlotTarget.targets(for: farm.statuses[printer.id])
                    if !targets.isEmpty {
                        NavigationLink {
                            slotList(printer, targets)
                        } label: {
                            HStack(spacing: 10) {
                                StateDot(state: farm.state(printer.id)).frame(width: 14)
                                Text(printer.name).font(.subheadline)
                                Text(printer.displayModel).font(.caption).foregroundStyle(Color.textMuted)
                            }
                        }
                    }
                }
            }
            .farmBackground()
            .navigationTitle("Assign by QR")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }

    private func slotList(_ printer: Printer, _ targets: [SlotTarget]) -> some View {
        List {
            ForEach(Dictionary(grouping: targets, by: \.unitTitle).keys.sorted(), id: \.self) { unit in
                Section(unit) {
                    ForEach(targets.filter { $0.unitTitle == unit }) { target in
                        NavigationLink {
                            ScanAssignView(slot: ScanSlot(printerId: printer.id, amsId: target.amsId, trayId: target.trayId,
                                                          title: target.title, trayType: target.trayType, trayProfile: target.trayProfile),
                                           store: store) { message in
                                dismiss()
                                onDone(message)
                            }
                        } label: {
                            HStack(spacing: 12) {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color(hexRGBA: target.colorHex) ?? Color.bgRaised)
                                    .frame(width: 28, height: 28)
                                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(Color.hairline, lineWidth: 0.75))
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(target.title)
                                    Text(subtitle(printer.id, target)).font(.caption).foregroundStyle(Color.textMuted)
                                }
                            }
                        }
                    }
                }
            }
        }
        .farmBackground()
        .navigationTitle(printer.name)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func subtitle(_ printerId: Int, _ target: SlotTarget) -> String {
        guard let current = store.assignment(printerId: printerId, amsId: target.amsId, trayId: target.trayId) else {
            return "On printer: \(target.filament)"
        }
        return "Assigned: \(store.spool(for: current)?.displayName ?? "spool #\(current.spoolId)")"
    }
}

/// The camera and the assign itself. Mirrors Bambuddy's QrAssignTargetModal: a label that isn't
/// a spool's (or is for the other inventory) is reported and scanning goes on; a built-in spool is
/// looked up first so a missing or archived one says so and a material mismatch asks first.
/// Spoolman spools go straight to the server, which checks them.
struct ScanAssignView: View {
    @Environment(\.api) private var api
    let slot: ScanSlot
    @ObservedObject var store: InventoryStore
    let finished: (String) -> Void

    private enum Camera { case checking, ready, denied, unsupported, unavailable }

    private struct PendingMismatch: Identifiable {
        let spoolId: Int
        let name: String
        let details: MaterialMismatch
        var id: Int { spoolId }
    }

    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var camera = Camera.checking
    @State private var modeReady = false
    @State private var busy = false
    @State private var errorMessage: String?
    @State private var mismatch: PendingMismatch?
    @State private var work: Task<Void, Never>?

    var body: some View {
        VStack(spacing: 16) {
            scanner
                .frame(maxWidth: .infinity)
                .frame(height: 340)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            VStack(spacing: 6) {
                Text("Assigning to \(slot.title)").font(.subheadline.weight(.semibold))
                Text("Point the camera at the spool's label. Tap the code to read it again.")
                    .font(.footnote).foregroundStyle(Color.textMuted).multilineTextAlignment(.center)
                if let errorMessage {
                    Text(errorMessage).font(.footnote).foregroundStyle(Color.statusError).multilineTextAlignment(.center)
                }
            }
            Spacer(minLength: 0)
        }
        .padding()
        .farmBackground()
        .navigationTitle("Scan spool")
        .navigationBarTitleDisplayMode(.inline)
        .task { await prepare() }
        .onDisappear { work?.cancel() }
        // Coming back from Settings after allowing the camera.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, camera == .denied || camera == .unavailable { Task { await prepare() } }
        }
        .alert("Material mismatch", isPresented: Binding(get: { mismatch != nil }, set: { if !$0 { cancelMismatch() } }), presenting: mismatch) { pending in
            Button("Cancel", role: .cancel) { cancelMismatch() }
            Button("Assign anyway") { confirmMismatch(pending) }
        } message: { pending in
            Text(pending.details.message(slot: slot.title))
        }
    }

    @ViewBuilder private var scanner: some View {
        switch camera {
        case .checking:
            ZStack { Color.bgRaised; ProgressView() }
        case .ready:
            ZStack {
                QRScannerView(onScan: handle, onUnavailable: { camera = .unavailable })
                if busy || !modeReady { Color.black.opacity(0.35); ProgressView().tint(.white) }
            }
        case .denied:
            unavailable("Camera access is off", "camera.fill",
                        "Allow LayerPal to use the camera in Settings to scan spool labels.") {
                Button("Open Settings") { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }
            }
        case .unsupported:
            unavailable("Can't scan on this device", "qrcode.viewfinder",
                        "This iPhone can't read codes with the camera. Use Assign spool to pick it from the list.") { EmptyView() }
        case .unavailable:
            unavailable("Camera unavailable", "camera.fill",
                        "The camera is in use or restricted. Try again in a moment.") {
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
        if !modeReady {
            // Which inventory the label's id belongs to, and whether to ask about a mismatch.
            await store.refreshMode()
            modeReady = true
        }
    }

    private func handle(_ payload: String) {
        guard camera == .ready, modeReady, !busy, mismatch == nil else { return }
        guard let scanned = SpoolQR.parse(payload) else {
            fail("That QR code isn't a spool label.")
            return
        }
        guard let id = SpoolQR.assignableId(scanned, spoolman: store.spoolman) else {
            fail("That's a Spoolman label, but Bambuddy isn't using Spoolman.")
            return
        }
        errorMessage = nil
        busy = true
        work = Task {
            if store.spoolman {
                await assign(id, name: store.spool(id)?.displayName)
            } else {
                await checkAndAssign(id)
            }
        }
    }

    private func checkAndAssign(_ id: Int) async {
        do {
            let spool = try await api.inventorySpool(id, spoolman: false)
            if Task.isCancelled { return }
            if spool.isArchived {
                fail("Spool #\(id) is archived. Restore it to assign it.")
                return
            }
            let profile = [spool.slicerFilamentName, spool.slicerFilament].compactMap { $0 }.first { !$0.isEmpty }
            if store.filamentWarnings,
               let details = MaterialMismatch.find(spoolMaterial: spool.material, spoolProfile: profile,
                                                   trayType: slot.trayType, trayProfile: slot.trayProfile) {
                mismatch = PendingMismatch(spoolId: id, name: spool.displayName, details: details) // still busy until answered
                return
            }
            await assign(id, name: spool.displayName)
        } catch APIError.http(404, _) {
            fail("There's no spool #\(id).")
        } catch {
            if !Task.isCancelled { fail(FriendlyError.message(error)) }
        }
    }

    private func assign(_ id: Int, name: String?) async {
        do {
            let result = try await store.assign(id, printerId: slot.printerId, amsId: slot.amsId, trayId: slot.trayId)
            InventoryHaptics.success()
            let detail = result.pendingConfig == true || result.configured == true ? " " + assignMessage(result) : ""
            finished("\(name ?? "Spool #\(id)") is now in \(slot.title).\(detail)")
        } catch {
            if !Task.isCancelled { fail(FriendlyError.message(error)) }
        }
    }

    private func confirmMismatch(_ pending: PendingMismatch) {
        mismatch = nil
        busy = true
        work = Task { await assign(pending.spoolId, name: pending.name) }
    }

    /// The same label won't come straight back while it stays in view; tap it or show another.
    private func cancelMismatch() {
        guard mismatch != nil else { return }
        mismatch = nil
        busy = false
    }

    private func fail(_ message: String) {
        errorMessage = message
        busy = false
        InventoryHaptics.error()
    }
}

/// Live camera scanner for QR codes only (VisionKit). Calls `onScan` with each code that comes
/// into view, and again when one is tapped.
struct QRScannerView: UIViewControllerRepresentable {
    let onScan: (String) -> Void
    let onUnavailable: () -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])],
                                                qualityLevel: .balanced,
                                                recognizesMultipleItems: false,
                                                isHighFrameRateTrackingEnabled: false,
                                                isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        context.coordinator.parent = self
        if !scanner.isScanning { try? scanner.startScanning() }
    }

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
        scanner.stopScanning()
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        var parent: QRScannerView

        init(parent: QRScannerView) { self.parent = parent }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            for item in addedItems { report(item) }
        }

        func dataScanner(_ dataScanner: DataScannerViewController, didTapOn item: RecognizedItem) {
            report(item)
        }

        func dataScanner(_ dataScanner: DataScannerViewController, becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
            parent.onUnavailable()
        }

        private func report(_ item: RecognizedItem) {
            if case let .barcode(code) = item, let payload = code.payloadStringValue { parent.onScan(payload) }
        }
    }
}
