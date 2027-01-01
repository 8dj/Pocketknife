import Foundation

/// Finds out who is behind an internet address. Answers are remembered until the app closes.
actor HostNames {
    static let shared = HostNames()

    private var names: [String: String] = [:]
    private var asked: Set<String> = []
    private var trackers: [String: String]?

    /// The name of an address, or nil when it has none. Most answers take a moment the first time.
    func name(of address: String) async -> String? {
        if let name = names[address] { return name }
        guard asked.insert(address).inserted else { return nil }
        let name = await Lookup.name(of: address)
        names[address] = name
        return name
    }

    /// The tracker an address belongs to, if it is one.
    func tracker(at address: String) async -> String? {
        if trackers == nil {
            trackers = [:]
            trackers = await Self.findTrackers()
        }
        return trackers?[address]
    }

    private static func findTrackers() async -> [String: String] {
        async let ordinary = addresses(of: Trackers.ordinaryHosts)
        async let known = addresses(of: Trackers.hosts)
        return Trackers.addresses(trackers: await known, ordinary: Set(await ordinary.flatMap(\.addresses)))
    }

    private static func addresses(of hosts: [String]) async -> [(host: String, addresses: [String])] {
        await withTaskGroup(of: (Int, [String]).self) { group in
            for (index, host) in hosts.enumerated() {
                // An ad blocker answers with an address that leads nowhere.
                group.addTask { (index, (await Lookup.addresses(of: host) ?? []).filter { $0 != "0.0.0.0" && $0 != "::" && !$0.hasPrefix("127.") }) }
            }
            var results = hosts.map { (host: $0, addresses: [String]()) }
            for await (index, addresses) in group { results[index].addresses = addresses }
            return results
        }
    }
}
