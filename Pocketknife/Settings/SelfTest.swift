import ActivityKit
import SwiftUI

/// Uses every tool once and writes down what came back, because what works depends on the iPhone and its iOS.
@MainActor
final class SelfTest: ObservableObject {
    enum Outcome: Equatable {
        case waiting, running
        case works(String)
        /// Nothing is broken, it just isn't set up or switched on.
        case off(String)
        case fails(Problem)
    }

    struct Check: Identifiable {
        let title: String
        let symbol: String
        /// These only make sense when the iPhone answers.
        var needsConnection = true
        let run: @MainActor () async throws -> Outcome
        var outcome = Outcome.waiting
        var id: String { title }
    }

    @Published private(set) var checks = SelfTest.all
    @Published private(set) var isRunning = false

    var isDone: Bool { !isRunning && checks.allSatisfy { $0.outcome != .waiting } }
    var failures: Int { checks.filter { if case .fails = $0.outcome { return true } else { return false } }.count }

    func run() async {
        guard !isRunning else { return }
        isRunning = true
        defer { isRunning = false }
        checks = Self.all
        var isConnected = true
        for index in checks.indices {
            if checks[index].needsConnection, !isConnected {
                checks[index].outcome = .off("Needs the connection")
                continue
            }
            checks[index].outcome = .running
            do {
                checks[index].outcome = try await Self.within(30, checks[index].run)
            } catch {
                if Task.isCancelled { checks[index].outcome = .waiting; return }
                checks[index].outcome = .fails(Problem(error))
                if index == 0 { isConnected = false }
            }
        }
    }

    /// What helps somebody who has to find out why something doesn't work.
    var report: String {
        let lines = checks.map { check in
            switch check.outcome {
            case .waiting, .running: return "… \(check.title)"
            case .works(let text): return "✓ \(check.title): \(text)"
            case .off(let text): return "– \(check.title): \(text)"
            case .fails(let problem): return "✗ \(check.title): \(problem.message)\n    \(problem.report.components(separatedBy: "\n").dropFirst().joined(separator: "\n    "))"
            }
        }
        return "Pocketknife \(AppInfo.version) (\(AppInfo.build)), \(DeviceInfo.identifier), \(DeviceInfo.system)\n" + lines.joined(separator: "\n")
    }

    /// Some questions to iOS can't be taken back, so this stops waiting for them instead.
    private static func within(_ seconds: Double, _ work: @escaping @MainActor () async throws -> Outcome) async throws -> Outcome {
        let task = Task { try await work() }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let once = Once<Outcome, Error>(continuation)
                Task { once.answer(await task.result) }
                Task {
                    try? await Task.sleep(for: .seconds(seconds))
                    once.answer(.failure(LinkError(.silence, detail: "Nothing after \(Int(seconds)) seconds")))
                    task.cancel()
                }
            }
        } onCancel: { task.cancel() }
    }

    // MARK: - The checks

    private static var all: [Check] {
        [
            Check(title: "Connection", symbol: "link", needsConnection: false) {
                try await Connection.shared.requireReady()
                return .works("Ready")
            },
            Check(title: "Battery", symbol: Tool.battery.symbol) {
                let battery = try await first(of: BatteryFeed.readings())
                return .works([battery.percent.map { "\($0) %" }, battery.cycles.map { "\($0) cycles" }, battery.health.map { "health \($0) %" }].compactMap { $0 }.joined(separator: ", "))
            },
            Check(title: "Performance", symbol: Tool.performance.symbol) {
                let processes = try await first(of: PerformanceFeed.processes())
                let frames = try await first(of: PerformanceFeed.frames())
                return .works("\(processes.count) processes, \(frames) frames a second")
            },
            Check(title: "Console", symbol: Tool.console.symbol) {
                let lines = try await first(of: LogFeed.batches())
                return .works("\(lines.count) \(lines.count == 1 ? "line" : "lines") at once")
            },
            Check(title: "Diagnostics", symbol: Tool.diagnostics.symbol) {
                let facts = try await DeviceFacts.current()
                return .works([facts.modelNumber, facts.build].compactMap { $0 }.joined(separator: ", "))
            },
            Check(title: "Permissions", symbol: Tool.permissions.symbol) {
                let apps = try await AppLibrary.shared.load(fresh: true)
                guard !apps.isEmpty else { throw LinkError(.service("list your apps"), detail: "The list is empty") }
                return .works("\(apps.count) apps")
            },
            Check(title: "Icon saver", symbol: Tool.icons.symbol) {
                let apps = try await AppLibrary.shared.load().prefix(3).map(\.id)
                var count = 0
                for try await (_, picture) in IconFeed.icons(of: Array(apps)) where UIImage(data: picture) != nil { count += 1 }
                guard count > 0 else { throw LinkError(.service("read app icons"), detail: "None for \(apps)") }
                return .works("\(count) of \(apps.count) icons")
            },
            Check(title: "Home Screen", symbol: Tool.homeScreen.symbol) {
                let layout = try await HomeScreenModel.read()
                return .works("\(layout.pages) pages, \(layout.apps.count) apps")
            },
            Check(title: "App traffic", symbol: Tool.traffic.symbol, needsConnection: false) {
                let recorder = TrafficRecorder.shared
                // One of its own, so that what was recorded stays.
                let proxy = recorder.isListening ? nil : TrafficProxy { _ in }
                try await proxy?.start()
                defer { proxy?.stop() }
                guard await TrafficProxy.answers() else { throw LinkError(.silence, detail: "Nothing answers on port \(ProxyRules.port)") }
                return recorder.isSetUp ? .works("Ready on this Wi-Fi") : .off("Works, but isn’t set up on this Wi-Fi")
            },
            Check(title: "Ad blocker", symbol: Tool.blocker.symbol, needsConnection: false) {
                async let ordinary = Lookup.addresses(of: "www.apple.com")
                async let ad = Lookup.addresses(of: BlockProfile.adHosts[0])
                switch BlockProfile.isBlocking(ordinary: await ordinary, ads: [await ad]) {
                case nil: return .off("No internet")
                case true?: return .works("Ads are blocked")
                case false?: return .off("Turned off")
                }
            },
            Check(title: "Wi-Fi check", symbol: Tool.wifi.symbol, needsConnection: false) {
                guard let wifi = NetworkScanner.wifi() else { return .off("No Wi-Fi") }
                return .works("Room for \(wifi.neighbors.count + 1) devices")
            },
            Check(title: "Dynamic Island", symbol: Tool.island.symbol, needsConnection: false) {
                guard LiveActivities.isPartInstalled else { return .off("This copy of Pocketknife was installed without the part that draws it") }
                return ActivityAuthorizationInfo().areActivitiesEnabled ? .works("Allowed") : .off("Live Activities are turned off for Pocketknife in Settings")
            },
            Check(title: "Apple Wallet", symbol: Tool.cards.symbol, needsConnection: false) {
                guard WalletModel.isThere else { return .off("No Wallet on this device") }
                await WalletModel.shared.refresh()
                return WalletModel.shared.certificate == nil ? .off("Needs a certificate") : .works("Certificate is there")
            }
        ]
    }

    private static func first<Value>(of feed: AsyncThrowingStream<Value, Error>) async throws -> Value {
        for try await value in feed { return value }
        throw LinkError(.silence, detail: "It ended without a value")
    }
}

struct SelfTestView: View {
    @StateObject private var test = SelfTest()
    @State private var didCopy = false

    var body: some View {
        ToolPage(title: "Test all tools", backLabel: "Back to Settings") {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.title3.bold()).foregroundStyle(Theme.text)
                    Text("Uses every tool once and shows what comes back. Nothing is changed.").font(.subheadline).foregroundStyle(Theme.secondary)
                }
                if test.isDone {
                    Button(didCopy ? "Copied" : "Copy report") {
                        UIPasteboard.general.string = test.report
                        didCopy = true
                    }
                    .buttonStyle(MainButtonStyle())
                    Button("Test again") { start() }.buttonStyle(MainButtonStyle(tint: Theme.chip, label: Theme.text))
                } else {
                    Button(action: start) { if test.isRunning { ProgressView().tint(.white) } else { Text("Start") } }
                        .buttonStyle(MainButtonStyle())
                        .disabled(test.isRunning)
                        .accessibilityLabel(test.isRunning ? "Testing" : "Start")
                }
            }
            .padding(18)
            .card()
            VStack(spacing: 0) {
                ForEach(test.checks) { check in SettingsRow(isLast: check.id == test.checks.last?.id) { row(check) } }
            }
            .card()
            FinePrint("The report has no names, addresses or serial numbers.")
        }
    }

    private func start() {
        didCopy = false
        Task { await test.run() }
    }

    private var title: String {
        if test.isRunning { return "Testing…" }
        guard test.isDone else { return "What works on this iPhone?" }
        return test.failures == 0 ? "Nothing is broken" : test.failures == 1 ? "1 tool has a problem" : "\(test.failures) tools have a problem"
    }

    private func row(_ check: SelfTest.Check) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: check.symbol).font(.body.weight(.semibold)).foregroundStyle(Theme.accent).frame(width: 28, height: 24).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(check.title).font(.body.weight(.semibold)).foregroundStyle(Theme.text)
                if let text = text(check.outcome) { Text(text).font(.subheadline).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 0)
            mark(check.outcome).frame(width: 26, height: 24)
        }
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }

    private func text(_ outcome: SelfTest.Outcome) -> String? {
        switch outcome {
        case .waiting, .running: return nil
        case .works(let text), .off(let text): return text
        case .fails(let problem): return problem.message
        }
    }

    @ViewBuilder
    private func mark(_ outcome: SelfTest.Outcome) -> some View {
        switch outcome {
        case .waiting: Color.clear
        case .running: ProgressView()
        case .works: CheckBadge().accessibilityHidden(false).accessibilityLabel("Works")
        case .off: Image(systemName: "minus.circle.fill").foregroundStyle(Theme.secondary).accessibilityLabel("Off")
        case .fails: Image(systemName: "exclamationmark.circle.fill").font(.title3).foregroundStyle(Theme.warning).accessibilityLabel("Problem")
        }
    }
}
