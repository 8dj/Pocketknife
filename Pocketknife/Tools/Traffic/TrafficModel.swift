import SwiftUI

@MainActor
final class TrafficModel: ObservableObject {
    struct App: Identifiable, Equatable {
        let id: Int
        let name: String
        let bytes: UInt64
        let places: [Place]
        var trackers: Int { places.filter(\.isTracker).count }
    }

    struct Place: Identifiable, Equatable {
        /// The address. Places with the same name are shown as one.
        let id: String
        let name: String
        let isTracker: Bool
    }

    @Published private(set) var apps: [App] = []
    @Published private(set) var lastMinute: UInt64 = 0
    @Published var isPaused = false

    private var ledger = TrafficLedger(ownProcess: Int(getpid()))
    /// The total at the end of each of the last 60 seconds.
    private var totals: [UInt64] = []
    private var processes: [Int: String] = [:]
    private var names: [String: String] = [:]
    private var places: [String: Place] = [:]
    private var asked: Set<String> = []

    func watch(_ runner: FeedRunner) async {
        ledger.isListingOldConnections = true
        async let learning: Void = learnNames()
        async let drawing: Void = draw(runner)
        await runner.run({ TrafficFeed.events() }) { events in events.forEach { ledger.add($0) } }
        _ = await (learning, drawing)
    }

    /// Once a second is enough for the eye, however fast the events come.
    private func draw(_ runner: FeedRunner) async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            if runner.phase == .live { ledger.isListingOldConnections = false }
            totals = Array((totals + [ledger.totalBytes]).suffix(61))
            if !isPaused { refresh() }
        }
    }

    private func refresh() {
        lastMinute = ledger.totalBytes - (totals.count > 60 ? totals[0] : 0)
        apps = ledger.ranking.prefix(40).map { user in
            var seen: [Place] = []
            for place in user.places {
                let known = places[place.address] ?? Place(id: place.address, name: place.address, isTracker: false)
                if !seen.contains(where: { $0.name == known.name }) { seen.append(known) }
                if asked.insert(place.address).inserted { Task { await identify(place.address) } }
            }
            let process = processes[user.id] ?? "Process \(user.id)"
            return App(id: user.id, name: names[process] ?? ProcessName.friendly(process), bytes: user.bytes, places: seen)
        }
    }

    private func identify(_ address: String) async {
        let plain = address.replacingOccurrences(of: "::ffff:", with: "")
        if let tracker = await HostNames.shared.tracker(at: plain) {
            places[address] = Place(id: address, name: tracker, isTracker: true)
        } else if let name = await HostNames.shared.name(of: plain) {
            places[address] = Place(id: address, name: HostName.short(name), isTracker: false)
        }
    }

    private func learnNames() async {
        names = await AppLibrary.shared.namesByExecutable()
        // Apps that start later show up under a number until the next look.
        while !Task.isCancelled {
            if let running = try? await TrafficFeed.runningProcesses() { processes.merge(running) { $1 } }
            try? await Task.sleep(for: .seconds(8))
        }
    }
}
