import Darwin
import Foundation
import Network

/// Something else on the same Wi-Fi.
struct NetworkDevice: Identifiable, Equatable {
    enum Kind { case router, thisPhone, tv, speaker, printer, computer, phone, home, unknown }

    let address: String
    var name: String
    var kind: Kind
    var id: String { address }

    static func inOrder(_ left: NetworkDevice, _ right: NetworkDevice) -> Bool {
        func rank(_ device: NetworkDevice) -> (Int, UInt32) {
            (device.kind == .router ? 0 : device.kind == .thisPhone ? 1 : 2, Subnet.number(device.address) ?? .max)
        }
        return rank(left) < rank(right)
    }
}

enum NetworkScanner {
    /// The services devices announce, and what that says about them.
    static let services: [(type: String, kind: NetworkDevice.Kind)] = [
        ("_airplay._tcp", .tv), ("_googlecast._tcp", .tv), ("_androidtvremote2._tcp", .tv), ("_amzn-wplay._tcp", .tv),
        ("_raop._tcp", .speaker), ("_sonos._tcp", .speaker), ("_spotify-connect._tcp", .speaker), ("_ipp._tcp", .printer),
        ("_ipps._tcp", .printer), ("_printer._tcp", .printer), ("_smb._tcp", .computer), ("_ssh._tcp", .computer),
        ("_companion-link._tcp", .unknown), ("_hap._tcp", .home), ("_matter._tcp", .home), ("_http._tcp", .unknown)
    ]

    /// The Wi-Fi's own address and size. Nil without Wi-Fi.
    static func wifi() -> Subnet? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return nil }
        defer { freeifaddrs(list) }
        for entry in sequence(first: first, next: { $0.pointee.ifa_next }) where String(cString: entry.pointee.ifa_name) == "en0" {
            guard let address = entry.pointee.ifa_addr, address.pointee.sa_family == sa_family_t(AF_INET),
                  let mask = entry.pointee.ifa_netmask else { continue }
            if let address = text(of: address), let mask = text(of: mask) { return Subnet(address: address, mask: mask) }
        }
        return nil
    }

    private static func text(of address: UnsafeMutablePointer<sockaddr>) -> String? {
        address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { Subnet.text(UInt32(bigEndian: $0.pointee.sin_addr.s_addr)) }
    }

    /// The list grows while it runs, because some devices take their time.
    static func devices(on wifi: Subnet) -> AsyncStream<[NetworkDevice]> {
        AsyncStream { continuation in
            let work = Task {
                let mine = Subnet.text(wifi.address)
                var found = [mine: NetworkDevice(address: mine, name: "This iPhone", kind: .thisPhone)]
                let router = await gateway()
                func publish() { continuation.yield(found.values.sorted(by: NetworkDevice.inOrder)) }
                publish()

                await withTaskGroup(of: [(address: String, name: String?, kind: NetworkDevice.Kind?)].self) { group in
                    group.addTask { await answering(wifi.neighbors).map { ($0, nil, nil) } }
                    for service in services { group.addTask { await announced(service.type).map { ($0.address, $0.name, service.kind) } } }
                    for await results in group {
                        for result in results where result.address != mine && Subnet.number(result.address) != nil {
                            var device = found[result.address] ?? NetworkDevice(address: result.address, name: "Unknown device", kind: .unknown)
                            if let name = result.name, device.name == "Unknown device" { device.name = name }
                            if let kind = result.kind, device.kind == .unknown { device.kind = kind }
                            if result.address == router { (device.name, device.kind) = ("Router", .router) }
                            found[result.address] = device
                        }
                        publish()
                    }
                }
                // Routers usually know the names of everyone else.
                for address in found.keys where found[address]?.name == "Unknown device" {
                    guard !Task.isCancelled else { break }
                    if let name = await Lookup.name(of: address)?.split(separator: ".").first, Int(name) == nil {
                        found[address]?.name = String(name)
                        publish()
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in work.cancel() }
        }
    }

    private static func gateway() async -> String? {
        let monitor = NWPathMonitor(requiredInterfaceType: .wifi)
        defer { monitor.cancel() }
        return await withCheckedContinuation { continuation in
            var isWaiting = true
            monitor.pathUpdateHandler = { path in
                guard isWaiting else { return }
                isWaiting = false
                let addresses = path.gateways.compactMap { endpoint -> String? in
                    guard case .hostPort(.ipv4(let address), _) = endpoint else { return nil }
                    return "\(address)".components(separatedBy: "%").first
                }
                continuation.resume(returning: addresses.first)
            }
            monitor.start(queue: DispatchQueue(label: "pocketknife.gateway"))
        }
    }

    /// Asks every address at once and collects who answers within three seconds.
    private static func answering(_ addresses: [String]) async -> [String] {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async { continuation.resume(returning: pingAll(addresses)) }
        }
    }

    private static func pingAll(_ addresses: [String]) -> [String] {
        let socket = Darwin.socket(AF_INET, SOCK_DGRAM, IPPROTO_ICMP)
        guard socket >= 0 else { return [] }
        defer { close(socket) }
        var patience = timeval(tv_sec: 0, tv_usec: 100_000)
        setsockopt(socket, SOL_SOCKET, SO_RCVTIMEO, &patience, socklen_t(MemoryLayout<timeval>.size))

        var answered: Set<String> = []
        func listen(until end: Date) {
            var buffer = [UInt8](repeating: 0, count: 512)
            while Date() < end {
                var sender = sockaddr_in()
                var length = socklen_t(MemoryLayout<sockaddr_in>.size)
                let count = withUnsafeMutablePointer(to: &sender) { pointer in
                    pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { recvfrom(socket, &buffer, buffer.count, 0, $0, &length) }
                }
                if count > 0, Ping.isAnswer(Array(buffer.prefix(count))) { answered.insert(Subnet.text(UInt32(bigEndian: sender.sin_addr.s_addr))) }
            }
        }
        // Wi-Fi loses some on the way, so everyone gets asked twice.
        for round in 0..<2 {
            for (index, address) in addresses.enumerated() where !answered.contains(address) {
                var target = sockaddr_in()
                target.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
                target.sin_family = sa_family_t(AF_INET)
                target.sin_addr.s_addr = (Subnet.number(address) ?? 0).bigEndian
                let packet = Ping.request(identifier: UInt16(truncatingIfNeeded: getpid()), number: UInt16(round * 10_000 + index))
                _ = withUnsafePointer(to: &target) { pointer in
                    pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        sendto(socket, packet, packet.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                    }
                }
                if index % 32 == 31 { usleep(5_000) }
            }
            listen(until: Date(timeIntervalSinceNow: 1.5))
        }
        return Array(answered)
    }

    /// Devices that announce a service, with the name they gave themselves.
    private static func announced(_ type: String) async -> [(address: String, name: String)] {
        let browser = NWBrowser(for: .bonjour(type: type, domain: nil), using: NWParameters())
        let found: [(NWEndpoint, String)] = await withCheckedContinuation { continuation in
            let queue = DispatchQueue(label: "pocketknife.browser")
            var endpoints: [(NWEndpoint, String)] = []
            browser.browseResultsChangedHandler = { results, _ in
                endpoints = results.compactMap { result in
                    guard case .service(let name, _, _, _) = result.endpoint else { return nil }
                    // Speakers put their hardware number in front: "A1B2C3@Living room".
                    return (result.endpoint, name.components(separatedBy: "@").last ?? name)
                }
            }
            browser.start(queue: queue)
            queue.asyncAfter(deadline: .now() + 3) {
                browser.cancel()
                continuation.resume(returning: endpoints)
            }
        }
        var devices: [(address: String, name: String)] = []
        for (endpoint, name) in found {
            if let address = await resolve(endpoint) { devices.append((address, name)) }
        }
        return devices
    }

    /// A connection is the way to turn a service into an address. It closes as soon as the address is known.
    private static func resolve(_ endpoint: NWEndpoint) async -> String? {
        let parameters = NWParameters.tcp
        (parameters.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options)?.version = .v4
        let connection = NWConnection(to: endpoint, using: parameters)
        return await withCheckedContinuation { continuation in
            let queue = DispatchQueue(label: "pocketknife.resolve")
            var isWaiting = true
            func finish(_ address: String?) {
                guard isWaiting else { return }
                isWaiting = false
                connection.cancel()
                continuation.resume(returning: address)
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if case .hostPort(.ipv4(let address), _)? = connection.currentPath?.remoteEndpoint {
                        finish("\(address)".components(separatedBy: "%").first)
                    } else { finish(nil) }
                case .failed, .cancelled: finish(nil)
                default: break
                }
            }
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + 2) { finish(nil) }
        }
    }
}
