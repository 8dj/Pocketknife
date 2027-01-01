import SwiftUI

/// iOS closes apps that use more memory than it likes. Xcode can lift that limit, and so can this.
@MainActor
final class BoostModel: ObservableObject {
    static let shared = BoostModel()

    @Published private(set) var busy: String?
    /// The process that has no limit anymore, by app.
    @Published private(set) var boosted: [String: UInt64] = [:]
    @Published private(set) var problems: [String: Problem] = [:]

    func boost(_ app: InstalledApp) async {
        guard busy == nil else { return }
        busy = app.id
        problems[app.id] = nil
        // Opening the other app sends this one to the background, and it still has something to do.
        let background = UIApplication.shared.beginBackgroundTask(withName: "RAM boost")
        defer { busy = nil; UIApplication.shared.endBackgroundTask(background) }
        do {
            try await Connection.shared.requireReady()
            boosted[app.id] = try await Self.lift(app)
        } catch { problems[app.id] = Problem(error) }
    }

    private static func lift(_ app: InstalledApp) async throws -> UInt64 {
        #if targetEnvironment(simulator)
        try await Task.sleep(for: .seconds(1))
        return 420
        #else
        return try await Tunnel.run { tunnel in
            let process = try AppControl.open(app.id, over: tunnel)
            try AppControl.liftMemoryLimit(of: process, over: tunnel)
            return process
        }
        #endif
    }

    /// An app that was closed starts with its limit again.
    func update(_ loads: [ProcessLoad]) {
        let running = Set(loads.map { UInt64($0.id) })
        for (app, process) in boosted where !running.contains(process) && busy != app { boosted[app] = nil }
    }
}

struct BoostView: View {
    @ObservedObject private var model = BoostModel.shared
    @StateObject private var runner = FeedRunner()
    @State private var loads: [ProcessLoad] = []

    var body: some View {
        ToolPage(title: "RAM boost") {
            HStack(spacing: 14) {
                ToolIcon(symbol: "memorychip")
                VStack(alignment: .leading, spacing: 2) {
                    Text("More memory for heavy apps").font(.title3.bold()).foregroundStyle(Theme.text)
                    Text("Lets a game use more, so it crashes less").font(.subheadline).foregroundStyle(Theme.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(18)
            .card()
            SignedApps(label: "Apps you signed") { app in row(app) }
            FinePrint("Opens the app and lifts the limit iOS gives it. That lasts until the app is fully closed. It can’t give your iPhone more memory than it has, so other apps may close sooner.")
        }
        .whileOpen(runner) {
            await runner.run({ PerformanceFeed.processes(every: 2) }) { values in
                loads = values
                model.update(values)
            }
        }
    }

    private func row(_ app: InstalledApp) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 14) {
                AppIcon(app: app, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(app.name).font(.body.weight(.semibold)).foregroundStyle(Theme.text).lineLimit(1)
                    Text(usage(of: app)).font(.subheadline).foregroundStyle(Theme.secondary).monospacedDigit()
                }
                Spacer(minLength: 0)
                if model.busy == app.id {
                    ProgressView().padding(.trailing, 20)
                } else if model.boosted[app.id] != nil {
                    Label("Boosted", systemImage: "checkmark.circle.fill").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.good)
                } else {
                    Button("Boost") { Task { await model.boost(app) } }.buttonStyle(PillButtonStyle()).disabled(model.busy != nil)
                }
            }
            if let problem = model.problems[app.id] {
                Text(problem.message).font(.footnote).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 10)
    }

    private func usage(of app: InstalledApp) -> String {
        guard let load = loads.first(where: { $0.name == app.executable }) else { return "Not open" }
        return "\(Int64(load.memory).formatted(.byteCount(style: .memory))) used"
    }
}
