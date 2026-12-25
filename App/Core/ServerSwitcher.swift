import SwiftUI
import UIKit

/// The selected server's name, with a menu to pick another. The queue, inventory, library and the other
/// per-server screens show the selected server; the farm shows every server.
/// Nothing shows with a single server.
struct ServerSwitcher: View {
    @EnvironmentObject private var servers: ServerList
    @State private var adding = false

    var body: some View {
        if servers.isMultiServer, let active = servers.active {
            Menu {
                Picker("Server", selection: Binding(get: { active.id }, set: { servers.setActive($0) })) {
                    ForEach(servers.servers) { Text($0.name).tag($0.id) }
                }
                Divider()
                Button { adding = true } label: { Label("Add a server", systemImage: "plus") }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "server.rack").foregroundStyle(Color.accentTeal)
                    Text(active.name).lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down").font(.caption2).foregroundStyle(Color.textMuted)
                }
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(Color.bgCard, in: Capsule())
                .overlay(Capsule().stroke(Color.hairline, lineWidth: 0.75))
            }
            .foregroundStyle(.primary)
            .accessibilityLabel("Server, \(active.name)")
            .accessibilityHint("Choose which server's queue, inventory and other screens to show")
            .sheet(isPresented: $adding) { AddServerSheet() }
        }
    }
}

extension View {
    /// Keeps the selected server in view under screens that show one server, with the menu to switch.
    func serverSwitcherBar(_ visible: Bool = true) -> some View {
        modifier(ServerSwitcherBar(visible: visible))
    }
}

/// The bar sits over the bottom of a navigation stack. A SwiftUI safe-area inset outside a NavigationStack
/// doesn't reach the scroll views inside it (iOS 26 and later), so their last rows stayed under the bar.
/// The stack's navigation controller gets the room as extra safe area instead, which every screen pushed
/// onto it inherits.
private struct ServerSwitcherBar: ViewModifier {
    let visible: Bool
    @EnvironmentObject private var servers: ServerList
    @State private var barHeight: CGFloat = 0
    /// How far that room raised the bar itself. It does when the stack holds the bar too (the iPad's detail
    /// column), and the bar is moved back down by as much so it stays at the bottom.
    @State private var lift: CGFloat = 0

    /// Space between the end of a list scrolled all the way down and the bar. Lists draw about 10 points
    /// past the end they report, so about 10 points show.
    private static let gap: CGFloat = 20

    func body(content: Content) -> some View {
        let shown = visible && servers.isMultiServer
        content
            .overlay(alignment: .bottom) {
                if shown {
                    ServerSwitcher()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(.bar)
                        .background(GeometryReader { geometry in
                            Color.clear
                                .onAppear { barHeight = geometry.size.height }
                                .onChange(of: geometry.size.height) { _, height in barHeight = height }
                        })
                        .offset(y: lift)
                }
            }
            .background(StackBottomRoom(room: shown && barHeight > 0 ? barHeight + Self.gap : 0, lift: $lift))
    }
}

/// Gives the navigation stack the bar sits over `room` more bottom safe area.
///
/// The room is set on the stack, never added to it: a page change or a server switch builds a new probe
/// while the stack it found can stay (the iPad's detail column), and probes that each added their share
/// stacked the room up page after page, pushing the bar higher every time. The stack records the room it
/// holds and the probe that set it; a probe that goes away takes its room back.
private struct StackBottomRoom: UIViewControllerRepresentable {
    let room: CGFloat
    @Binding var lift: CGFloat

    func makeUIViewController(context: Context) -> Probe { Probe() }

    func updateUIViewController(_ probe: Probe, context: Context) {
        probe.room = room
        let lift = $lift
        probe.onLift = { value in
            // Not during the view update that called this.
            Task { @MainActor in if lift.wrappedValue != value { lift.wrappedValue = value } }
        }
        probe.apply()
        // A stack rebuilt in this update (a server switch) is attached a moment later.
        Task { @MainActor in probe.apply() }
    }

    static func dismantleUIViewController(_ probe: Probe, coordinator: ()) {
        probe.release()
    }

    final class Probe: UIViewController {
        var room: CGFloat = 0
        var onLift: ((CGFloat) -> Void)?
        private weak var stack: UINavigationController?

        override func loadView() {
            view = UIView()
            view.isUserInteractionEnabled = false
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            apply()
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            apply()
        }

        override func willMove(toParent parent: UIViewController?) {
            super.willMove(toParent: parent)
            // Leaving the hierarchy; if it comes back, the next layout pass applies the room again.
            if parent == nil { release() }
        }

        func apply() {
            let found = ownStack()
            if found !== stack {
                stack?.releaseServerBarRoom(by: self)
                stack = found
            }
            guard let stack else {
                onLift?(0)
                return
            }
            stack.setServerBarRoom(room, by: self)
            onLift?(view.isDescendant(of: stack.view) ? room : 0)
        }

        func release() {
            stack?.releaseServerBarRoom(by: self)
            stack = nil
        }

        /// The on-screen navigation controller this probe sits behind: of those under the same host, the one
        /// covering the probe most (the iPad sidebar's stack doesn't), the innermost on a tie. In the iPad's
        /// detail column the stack is the column's own navigation controller, above the probe instead.
        private func ownStack() -> UINavigationController? {
            guard let host = parent, let window = view.window else { return stack }
            let mine = view.convert(view.bounds, to: window)
            var best: (nav: UINavigationController, overlap: CGFloat, depth: Int)?
            func visit(_ controller: UIViewController, depth: Int) {
                for child in controller.children where child !== self {
                    if let nav = child as? UINavigationController, nav.view.window === window {
                        let overlap = nav.view.convert(nav.view.bounds, to: window).intersection(mine)
                        let area = overlap.isNull ? 0 : overlap.width * overlap.height
                        let better = best.map { area > $0.overlap || (area == $0.overlap && depth > $0.depth) } ?? true
                        if area > 0, better { best = (nav, area, depth) }
                    }
                    visit(child, depth: depth + 1)
                }
            }
            visit(host, depth: 0)
            return best?.nav ?? navigationController
        }
    }
}

/// The server bar's room in a stack's extra bottom safe area, and the probe that set it.
private final class ServerBarRoom {
    var room: CGFloat = 0
    weak var owner: AnyObject?
}

private enum ServerBarRoomKey {
    static var key: UInt8 = 0
}

private extension UINavigationController {
    private var serverBarRoom: ServerBarRoom {
        if let record = objc_getAssociatedObject(self, &ServerBarRoomKey.key) as? ServerBarRoom { return record }
        let record = ServerBarRoom()
        objc_setAssociatedObject(self, &ServerBarRoomKey.key, record, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return record
    }

    /// Makes the bar's share of the extra bottom safe area `room`. Anything else in it stays.
    func setServerBarRoom(_ room: CGFloat, by owner: AnyObject) {
        let record = serverBarRoom
        record.owner = owner
        guard record.room != room else { return }
        additionalSafeAreaInsets.bottom += room - record.room
        record.room = room
    }

    /// Takes the bar's room back, unless another probe has set it since.
    func releaseServerBarRoom(by owner: AnyObject) {
        let record = serverBarRoom
        guard record.owner === owner, record.room != 0 else { return }
        additionalSafeAreaInsets.bottom -= record.room
        record.room = 0
        record.owner = nil
    }
}

extension MoreItem {
    /// Screens that show the selected server only. The camera wall shows every server, and LayerPal's own
    /// settings list them all.
    var followsSelectedServer: Bool { self != .camWall && self != .settings }
}
