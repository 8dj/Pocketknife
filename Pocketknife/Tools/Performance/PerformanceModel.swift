import SwiftUI

@MainActor
final class PerformanceModel: ObservableObject {
    /// The last minute, one value a second, newest last.
    @Published private(set) var history: [Double] = []
    @Published private(set) var memoryUsed: Double?
    @Published private(set) var frames: Int?
    @Published private(set) var busiest: [Row] = []

    struct Row: Identifiable, Equatable {
        let id: Int
        let name: String
        let percent: Int
    }

    private var names: [String: String] = [:]
    private let cores = Double(ProcessInfo.processInfo.activeProcessorCount)

    var processor: Double? { history.last }

    /// The parts that need no connection.
    func watchSystem() async {
        var last = SystemLoad.ticks()
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            let now = SystemLoad.ticks()
            if let now, let last, let percent = now.percent(since: last) {
                history = Array((history + [percent]).suffix(60))
            }
            last = now
            memoryUsed = SystemLoad.memoryUsed().map { Double($0) / 1_073_741_824 }
        }
    }

    func watchProcesses(_ runner: FeedRunner) async {
        if names.isEmpty { Task { await learnNames() } }
        await runner.run({ PerformanceFeed.processes() }) { loads in
            busiest = loads.prefix(5).compactMap { load in
                let percent = Int((load.processor / cores).rounded())
                return percent > 0 ? Row(id: load.id, name: name(of: load.name), percent: percent) : nil
            }
        }
    }

    /// Frames come over a second connection. Without them the rest still works.
    func watchFrames() async {
        do {
            try await Connection.shared.requireReady()
            for try await value in PerformanceFeed.frames() { frames = value }
        } catch { frames = nil }
    }

    private func learnNames() async {
        names = await AppLibrary.shared.namesByExecutable()
    }

    private func name(of process: String) -> String { names[process] ?? ProcessName.friendly(process) }
}

/// Parts of iOS that people see but know under another name.
enum ProcessName {
    static func friendly(_ process: String) -> String {
        // Some lists cut names off after 16 letters.
        if process.hasPrefix("com.apple.WebKit") { return "Web pages" }
        switch process {
        case "SpringBoard": return "Home Screen"
        case "kernel_task", "launchd": return "iOS"
        case "backboardd": return "Screen and touch"
        case "mediaserverd", "audiomxd": return "Sound and video"
        case "mDNSResponder": return "Name lookup"
        case "apsd": return "Notifications"
        case "nsurlsessiond": return "Background downloads"
        case "cloudd", "bird": return "iCloud"
        case "identityservicesd", "imagent": return "iMessage and FaceTime"
        case "locationd": return "Location"
        case "trustd": return "Certificates"
        case "appstored", "itunesstored": return "App Store"
        default: return process
        }
    }
}
