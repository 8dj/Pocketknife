import CFNetwork
import SwiftUI

/// Listens while other apps are open, because those are what people want to see.
@MainActor
final class TrafficRecorder: ObservableObject {
    static let shared = TrafficRecorder()

    enum Phase: Equatable {
        case idle
        case listening(since: Date)
        /// iOS was about to put the app to sleep. Then nothing would answer on the port, and the internet would hang.
        case asleep
        case failed(Problem)
    }

    struct App: Identifiable, Equatable {
        let id: String
        let name: String
        let bytes: UInt64
        let places: [Place]
        var trackers: Int { places.filter(\.isTracker).count }
    }

    struct Place: Identifiable, Equatable {
        /// The host.
        let id: String
        let bytes: UInt64
        let isTracker: Bool
    }

    @Published private(set) var phase = Phase.idle
    /// Whether the Wi-Fi the iPhone is on leads here.
    @Published private(set) var isSetUp = TrafficRecorder.readSetting()
    @Published private(set) var apps: [App] = []
    /// Newest first.
    @Published private(set) var visits: [TrafficLog.Visit] = []
    @Published private(set) var bytes: UInt64 = 0
    @Published private(set) var count = 0

    private var proxy: TrafficProxy?
    private var log = TrafficLog()
    private var names: [String: String] = [:]
    private var watchdog: Task<Void, Never>?
    private let keepAwake = KeepAwake(required: true, usesLocation: false)

    var isListening: Bool { if case .listening = phase { return true } else { return false } }

    private init() {}

    func start() async {
        guard proxy == nil else { return }
        let proxy = TrafficProxy { error in
            Task { @MainActor in TrafficRecorder.shared.end(.failed(Self.problem(error))) }
        }
        self.proxy = proxy
        log = TrafficLog()
        refresh()
        keepAwake.hold()
        do {
            try await proxy.start()
            phase = .listening(since: .now)
        } catch { return end(.failed(Self.problem(error))) }
        watchdog = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
                let app = UIApplication.shared
                if app.applicationState == .background, !BackgroundAudioManager.shared.isPlaying, app.backgroundTimeRemaining < 10 { end(.asleep) }
            }
        }
    }

    func stop() { end(.idle) }

    private func end(_ phase: Phase) {
        guard let proxy else { return }
        proxy.stop()
        log = proxy.snapshot
        self.proxy = nil
        watchdog?.cancel()
        keepAwake.release()
        self.phase = phase
        refresh()
    }

    /// For as long as the page is open.
    func watch() async {
        // Only when it costs nothing. The names that apps give themselves are good enough.
        if names.isEmpty, Connection.shared.state == .ready { names = await AppLibrary.shared.namesByExecutable() }
        while !Task.isCancelled {
            isSetUp = Self.readSetting()
            refresh()
            try? await Task.sleep(for: .seconds(1))
        }
    }

    private func refresh() {
        if let proxy { log = proxy.snapshot }
        guard log.count != count || log.bytes != bytes || apps.isEmpty != log.users.isEmpty else { return }
        (count, bytes) = (log.count, log.bytes)
        visits = log.visits.suffix(200).reversed()
        apps = log.ranking.map { user in
            let places = user.places.sorted { ($0.bytes, $1.host) > ($1.bytes, $0.host) }
            return App(
                id: user.id, name: name(of: user.id), bytes: user.bytes,
                places: places.map { Place(id: $0.host, bytes: $0.bytes, isTracker: Trackers.isTracker($0.host)) }
            )
        }
    }

    func name(of app: String) -> String {
        app.isEmpty ? "Didn’t say" : names[app] ?? AgentName.readable(app)
    }

    /// Everything as a table, for a spreadsheet.
    var table: SharedFile { SharedFile(name: "App traffic.csv", data: Data(log.table(name: name).utf8)) }

    private static func problem(_ error: Error) -> Problem {
        Problem(error, message: "Pocketknife couldn’t start listening. Close other network tools and try again.")
    }

    private static func readSetting() -> Bool {
        #if targetEnvironment(simulator)
        // The Simulator has the Mac's settings.
        if UserDefaults.standard.bool(forKey: "trafficIsSetUp") { return true }
        #endif
        return ProxyRules.isSet(in: CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any] ?? [:])
    }
}
