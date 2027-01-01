import ActivityKit
import SwiftUI

/// Processor and frames in the Dynamic Island, over whatever app is open.
@MainActor
final class PerformanceOverlay: ObservableObject {
    static let shared = PerformanceOverlay()
    private static let kind = "performance"

    @Published private(set) var isOn = false
    @Published private(set) var problem: String?
    private var work: Task<Void, Never>?
    private var frames: Int?
    private let keepAwake = KeepAwake(required: true, usesLocation: false)

    private init() {}

    func start() {
        guard !isOn else { return }
        problem = nil
        do {
            let activity = try Activity.request(
                attributes: IslandAttributes(kind: Self.kind), content: .init(state: Self.content(processor: nil, frames: nil), staleDate: nil)
            )
            isOn = true
            keepAwake.hold()
            work = Task { await run(activity) }
        } catch { problem = IslandModel.explain(error) }
    }

    func stop() { work?.cancel() }

    private func run(_ activity: Activity<IslandAttributes>) async {
        frames = nil
        // Without the connection there are no frames, and the rest still works.
        let counter = Task { for try await value in PerformanceFeed.frames() { frames = value } }
        var last = SystemLoad.ticks()
        // People can swipe it away as well.
        while !Task.isCancelled, activity.activityState == .active || activity.activityState == .stale {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { break }
            let now = SystemLoad.ticks()
            let processor = now.flatMap { now in last.flatMap { now.percent(since: $0) } }
            last = now
            await activity.update(.init(state: Self.content(processor: processor, frames: frames), staleDate: .now.addingTimeInterval(20)))
        }
        counter.cancel()
        await activity.end(nil, dismissalPolicy: .immediate)
        keepAwake.release()
        isOn = false
    }

    private static func content(processor: Double?, frames: Int?) -> IslandContent {
        var content = IslandContent(layout: .readings)
        content.symbol = "waveform.path.ecg"
        content.title = processor.map { "\(Int($0.rounded()))%" } ?? "–"
        content.status = frames.map { "\($0) fps" } ?? SystemLoad.memoryUsed().map { "\((Double($0) / 1_073_741_824).formatted(.number.precision(.fractionLength(1)))) GB" } ?? "–"
        return content
    }

    /// One that is still there when the app starts belongs to a run that is over.
    static func endLeftover() async {
        for old in Activity<IslandAttributes>.activities where old.attributes.kind == kind { await old.end(nil, dismissalPolicy: .immediate) }
    }
}

/// The switch for it, on the Performance page.
struct OverlayRow: View {
    @ObservedObject private var overlay = PerformanceOverlay.shared

    var body: some View {
        if LiveActivities.isPartInstalled {
            VStack(alignment: .leading, spacing: 8) {
                Toggle(isOn: Binding(get: { overlay.isOn }, set: { $0 ? overlay.start() : overlay.stop() })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Show over other apps").font(.body.weight(.semibold)).foregroundStyle(Theme.text)
                        Text("In the Dynamic Island").font(.subheadline).foregroundStyle(Theme.secondary)
                    }
                }
                .tint(Theme.fill)
                if let problem = overlay.problem { Text(problem).font(.footnote).foregroundStyle(Theme.warning) }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .card()
        }
    }
}
