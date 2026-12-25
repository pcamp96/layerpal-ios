import DeclaredAgeRange
import SwiftUI

/// Some places require apps to ask Apple for the person's age range. LayerPal asks only where a law
/// applies, and nothing in the app changes with the answer. The range is never read, stored, logged or
/// sent: only the time of the last answer is kept, so nobody is asked more than once a day.
@MainActor
final class AgeCheck: ObservableObject {
    static let shared = AgeCheck()

    static let gates = (13, 16, 18)
    static let lastAnswerKey = "ageCheckLastAnswer"
    private static let reuseInterval: TimeInterval = 24 * 60 * 60

    /// A law applies and Apple hasn't been asked in the last day. Never blocks anything.
    @Published private(set) var needsAnswer = false

    private let defaults: UserDefaults
    private let isRequired: () async throws -> Bool
    private var hasBegun = false
    private var isAsking = false

    init(defaults: UserDefaults = .standard, isRequired: @escaping () async throws -> Bool = AgeCheck.isRequiredBySystem) {
        self.defaults = defaults
        self.isRequired = isRequired
    }

    /// Finds out whether to ask. Runs once per launch and shows nothing.
    func begin(now: Date = Date()) async {
        guard !hasBegun else { return }
        hasBegun = true
        // An error means there's no way to know whether a law applies. Try again next launch.
        guard let required = try? await isRequired() else { return }
        guard required else {
            defaults.removeObject(forKey: Self.lastAnswerKey)
            return
        }
        needsAnswer = !answeredRecently(now: now)
    }

    /// Apple may show its own sheet here, so call it when nothing else is on screen. Sharing and declining
    /// count the same. After an error, the next launch asks again.
    func ask(now: Date = Date(), request: () async throws -> Void) async {
        guard needsAnswer, !isAsking else { return }
        isAsking = true
        defer {
            isAsking = false
            needsAnswer = false
        }
        do {
            try await request()
            defaults.set(now, forKey: Self.lastAnswerKey)
        } catch {}
    }

    private func answeredRecently(now: Date) -> Bool {
        guard let date = defaults.object(forKey: Self.lastAnswerKey) as? Date else { return false }
        return (0 ..< Self.reuseInterval).contains(now.timeIntervalSince(date))
    }

    /// Apple decides which places count, so there's no list of regions here to keep up to date.
    nonisolated static func isRequiredBySystem() async throws -> Bool {
        guard #available(iOS 26.2, *) else { return false }
        #if DEBUG
            if let simulated = SimulatedAge.current { return simulated != .notRequired }
        #endif
        guard try await AgeRangeService.shared.isEligibleForAgeFeatures else { return false }
        guard #available(iOS 26.4, *) else { return true }
        return try await AgeRangeService.shared.requiredRegulatoryFeatures.contains(.declaredAgeRangeRequired)
    }
}

#if DEBUG
    /// Launch argument `-simulatedAge notRequired|shared|declined|error` tries each path in the simulator.
    /// `system` treats a law as applying and shows Apple's real sheet.
    private enum SimulatedAge: String {
        case notRequired, shared, declined, error, system

        static var current: SimulatedAge? {
            UserDefaults.standard.string(forKey: "simulatedAge").flatMap(SimulatedAge.init)
        }
    }
#endif

extension View {
    /// Asks Apple for the age range when a law needs it and `isReady`, meaning nothing else is on screen.
    @ViewBuilder
    func ageCheck(isReady: Bool) -> some View {
        if #available(iOS 26.2, *) {
            modifier(AgeCheckModifier(isReady: isReady))
        } else {
            self
        }
    }
}

@available(iOS 26.2, *)
private struct AgeCheckModifier: ViewModifier {
    let isReady: Bool
    @ObservedObject private var check = AgeCheck.shared
    @Environment(\.requestAgeRange) private var requestAgeRange

    func body(content: Content) -> some View {
        content
            .task { await check.begin() }
            .task(id: isReady && check.needsAnswer) {
                guard isReady, check.needsAnswer else { return }
                // Let the setup screen finish closing.
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }

                // Apple's sheet makes the app inactive, which cancels this task but must not cancel the request.
                Task {
                    await check.ask {
                        #if DEBUG
                            switch SimulatedAge.current {
                            case .error: throw URLError(.notConnectedToInternet)
                            case .shared, .declined: return
                            default: break
                            }
                        #endif
                        _ = try await requestAgeRange(ageGates: AgeCheck.gates.0, AgeCheck.gates.1, AgeCheck.gates.2)
                    }
                }
            }
    }
}
