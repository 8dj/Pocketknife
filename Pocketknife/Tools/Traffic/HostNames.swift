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
        let name = await Self.onQueue { Self.reverseLookup(address) }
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
            for (index, host) in hosts.enumerated() { group.addTask { (index, await onQueue { lookup(host) }) } }
            var results = hosts.map { (host: $0, addresses: [String]()) }
            for await (index, addresses) in group { results[index].addresses = addresses }
            return results
        }
    }

    // MARK: - Blocking calls

    /// A few at a time. Swift's own threads must not be blocked.
    private static let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 8
        queue.qualityOfService = .utility
        return queue
    }()

    private static func onQueue<Value>(_ work: @escaping () -> Value) async -> Value {
        await withCheckedContinuation { continuation in queue.addOperation { continuation.resume(returning: work()) } }
    }

    private static func lookup(_ host: String) -> [String] {
        var hints = addrinfo()
        hints.ai_socktype = SOCK_STREAM
        var list: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &list) == 0 else { return [] }
        defer { freeaddrinfo(list) }
        return sequence(first: list, next: { $0?.pointee.ai_next }).compactMap { entry in
            guard let entry, let address = entry.pointee.ai_addr else { return nil }
            return text(of: address, length: entry.pointee.ai_addrlen, flags: NI_NUMERICHOST)
        }
        // An ad blocker answers with an address that leads nowhere.
        .filter { $0 != "0.0.0.0" && $0 != "::" && !$0.hasPrefix("127.") }
    }

    private static func reverseLookup(_ address: String) -> String? {
        var hints = addrinfo()
        hints.ai_flags = AI_NUMERICHOST
        hints.ai_socktype = SOCK_STREAM
        var list: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(address, nil, &hints, &list) == 0, let entry = list, let target = entry.pointee.ai_addr else { return nil }
        defer { freeaddrinfo(list) }
        return text(of: target, length: entry.pointee.ai_addrlen, flags: NI_NAMEREQD)
    }

    private static func text(of address: UnsafeMutablePointer<sockaddr>, length: socklen_t, flags: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        guard getnameinfo(address, length, &buffer, socklen_t(buffer.count), nil, 0, flags) == 0 else { return nil }
        return String(cString: buffer)
    }
}
