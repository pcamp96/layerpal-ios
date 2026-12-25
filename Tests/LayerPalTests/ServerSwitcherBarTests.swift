@testable import LayerPal
import SwiftUI
import UIKit
import XCTest

private final class BarTestKeys: APIKeyStore {
    var items: [String: String] = [:]
    func key(account: String) -> String? { items[account] }
    func setKey(_ key: String?, account: String) { items[account] = key }
    func legacyKey() -> String? { nil }
    func removeLegacyKey() {}
}

private final class PageModel: ObservableObject {
    @Published var page = 0
    @Published var tab = 0
}

/// The iPad layout (SidebarRootView): the detail column gets a new id, so a new stack, on every page.
private struct SplitHarness: View {
    @ObservedObject var model: PageModel

    var body: some View {
        NavigationSplitView {
            List { ForEach(0 ..< 8, id: \.self) { Text("Page \($0)") } }
        } detail: {
            NavigationStack {
                List { ForEach(0 ..< 80, id: \.self) { Text("Page \(model.page), row \($0)") } }
                    .navigationTitle("Page \(model.page)")
            }
            .id(model.page)
            .serverSwitcherBar()
        }
    }
}

/// The iPhone layout (RootView's tabs): each tab's stack carries its own bar.
private struct TabHarness: View {
    @ObservedObject var model: PageModel

    var body: some View {
        TabView(selection: $model.tab) {
            NavigationStack { List { ForEach(0 ..< 80, id: \.self) { Text("Queue row \($0)") } }.navigationTitle("Queue") }
                .serverSwitcherBar()
                .tabItem { Label("Queue", systemImage: "list.number") }
                .tag(0)
            NavigationStack { List { ForEach(0 ..< 80, id: \.self) { Text("Prints row \($0)") } }.navigationTitle("Prints") }
                .serverSwitcherBar()
                .tabItem { Label("Prints", systemImage: "clock") }
                .tag(1)
        }
    }
}

/// The server bar gives the navigation stack under it extra bottom safe area so lists scroll clear of it.
/// That room must not pile up when pages change (it once grew by a bar's height per page, pushing the
/// bar and everything at the bottom higher each time).
final class ServerSwitcherBarTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!
    private var servers: ServerList!
    private var window: UIWindow?

    @MainActor
    override func setUp() async throws {
        suiteName = "ServerSwitcherBarTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        servers = ServerList(store: ServerStore(defaults: defaults, keys: BarTestKeys()))
        servers.add(name: "Home", url: URL(string: "https://home.example.com/")!)
        servers.add(name: "Work", url: URL(string: "https://work.example.com/")!)
        XCTAssertTrue(servers.isMultiServer)
    }

    @MainActor
    override func tearDown() async throws {
        window?.isHidden = true
        window = nil
        defaults.removePersistentDomain(forName: suiteName)
    }

    @MainActor
    func testSidebarPagesKeepTheBarWhereItIs() async throws {
        let model = PageModel()
        let host = try show(SplitHarness(model: model), sizeClass: .regular)
        await settle()

        var readings: [Reading] = []
        for page in 1 ... 6 {
            model.page = page
            await settle()
            readings.append(reading(host, save: page == 1 || page == 6 ? "sidebar-page-\(page)" : nil))
        }
        print("BAR-READINGS sidebar", readings.map(\.description))

        let first = try XCTUnwrap(readings.first)
        XCTAssertGreaterThan(first.extraBottom, 0, "the bar should give the stack some room")
        for later in readings.dropFirst() {
            XCTAssertEqual(later.extraBottom, first.extraBottom, accuracy: 0.5, "room piled up: \(readings)")
            XCTAssertEqual(later.barBottom, first.barBottom, accuracy: 0.5, "the bar moved: \(readings)")
        }
        // The bar sits at the bottom of the screen, just above the home indicator, not floating above it:
        // the icon's lowest row is the capsule's and the bar's padding (about 15 points) above that line.
        let window = try XCTUnwrap(window)
        let above = window.bounds.height - window.safeAreaInsets.bottom - first.barBottom
        XCTAssertTrue((5 ... 30).contains(above), "the bar sits \(above) points above the home indicator: \(readings)")
    }

    @MainActor
    func testTabSwitchesKeepTheRoomOnce() async throws {
        let model = PageModel()
        let host = try show(TabHarness(model: model), sizeClass: .compact)
        await settle()

        var readings: [Reading] = []
        for step in 1 ... 6 {
            model.tab = step % 2
            await settle()
            readings.append(reading(host, save: step == 6 ? "tabs-after-switching" : nil))
        }
        print("BAR-READINGS tabs", readings.map(\.description))

        let first = try XCTUnwrap(readings.first)
        XCTAssertGreaterThan(first.extraBottom, 0)
        for later in readings.dropFirst() {
            XCTAssertEqual(later.extraBottom, first.extraBottom, accuracy: 0.5, "room piled up: \(readings)")
            XCTAssertEqual(later.barBottom, first.barBottom, accuracy: 0.5, "the bar moved: \(readings)")
        }
    }

    // MARK: Helpers

    private struct Reading: CustomStringConvertible {
        /// The largest extra bottom safe area on any on-screen navigation controller.
        let extraBottom: CGFloat
        /// Lowest point of the server menu's teal icon in window coordinates (-1 when it isn't on screen).
        let barBottom: CGFloat
        var description: String { "extra \(extraBottom), bar bottom \(barBottom)" }
    }

    @MainActor
    private func show(_ view: some View, sizeClass: UIUserInterfaceSizeClass) throws -> UIViewController {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.traitOverrides.horizontalSizeClass = sizeClass
        let host = UIHostingController(rootView: AnyView(view.environmentObject(servers)))
        window.rootViewController = host
        window.makeKeyAndVisible()
        self.window = window
        return host
    }

    @MainActor
    private func settle() async {
        for _ in 0 ..< 6 {
            window?.layoutIfNeeded()
            try? await Task.sleep(nanoseconds: 120_000_000)
        }
    }

    @MainActor
    private func reading(_ host: UIViewController, save name: String? = nil) -> Reading {
        let window = window!
        let navs = controllers(under: host).compactMap { $0 as? UINavigationController }
            .filter { $0.view.window === window && !$0.view.isHidden }
        let extra = navs.map(\.additionalSafeAreaInsets.bottom).max() ?? 0
        let image = snapshot(name)
        return Reading(extraBottom: extra, barBottom: tealIconBottom(image) ?? -1)
    }

    private func controllers(under root: UIViewController) -> [UIViewController] {
        [root] + root.children.flatMap { controllers(under: $0) }
    }

    /// Unit tests can't read SwiftUI's accessibility tree, so the bar is found in a snapshot: the server
    /// menu's icon is the only accent-teal (#0E8C7E) thing on screen.
    private func tealIconBottom(_ image: UIImage) -> CGFloat? {
        guard let cg = image.cgImage, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let width = cg.width, height = cg.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        var lowest: Int?
        for y in 0 ..< height {
            for x in 0 ..< width {
                let i = (y * width + x) * 4
                let r = Int(pixels[i]), g = Int(pixels[i + 1]), b = Int(pixels[i + 2])
                if abs(r - 0x0E) < 45, abs(g - 0x8C) < 45, abs(b - 0x7E) < 45, g > r + 50 { lowest = y }
            }
        }
        return lowest.map { CGFloat($0) / image.scale }
    }

    @MainActor
    private func snapshot(_ name: String?) -> UIImage {
        let window = window!
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        if let name {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("bar-\(name).png")
            try? image.pngData()?.write(to: url)
            print("BAR-SNAPSHOT \(url.path)")
            let attachment = XCTAttachment(image: image)
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        return image
    }
}
