import Foundation

/// Something that happened on the iPhone's network connections.
enum TrafficEvent: Equatable {
    case opened(connection: UInt64, process: Int, address: String, port: Int)
    /// Totals since the connection opened.
    case moved(connection: UInt64, received: UInt64, sent: UInt64)
}

/// Adds up which process talks to which address.
struct TrafficLedger: Equatable {
    struct Place: Equatable {
        let address: String
        let port: Int
        var bytes: UInt64 = 0
    }

    struct User: Identifiable, Equatable {
        /// The process number.
        let id: Int
        var places: [Place] = []
        var bytes: UInt64 { places.reduce(0) { $0 + $1.bytes } }
    }

    private struct Connection: Equatable {
        let process: Int
        let address: String
        let port: Int
        /// Nil until the first count, for connections that were open before anyone listened.
        var bytes: UInt64?
    }

    private var connections: [UInt64: Connection] = [:]
    private(set) var users: [Int: User] = [:]
    private(set) var totalBytes: UInt64 = 0
    /// Its own traffic would count itself.
    let ownProcess: Int
    /// At first iOS lists the connections that are already open, with everything they ever moved.
    /// What they moved before isn't happening now, so it only becomes their starting point.
    var isListingOldConnections = false

    init(ownProcess: Int) { self.ownProcess = ownProcess }

    /// Busiest first. Connections that never carried anything don't count.
    var ranking: [User] {
        users.values.filter { $0.bytes > 0 }.sorted { ($0.bytes, $1.id) > ($1.bytes, $0.id) }
    }

    mutating func add(_ event: TrafficEvent) {
        switch event {
        case let .opened(number, process, address, port):
            guard process != ownProcess, Self.isOutside(address) else { return }
            connections[number] = Connection(process: process, address: address, port: port, bytes: isListingOldConnections ? nil : 0)
        case let .moved(number, received, sent):
            guard var connection = connections[number] else { return }
            let total = received + sent
            let before = connection.bytes ?? total
            // A number can be given to a new connection, which starts from zero again.
            let added = total >= before ? total - before : total
            connection.bytes = total
            connections[number] = connection
            guard added > 0 else { return }
            totalBytes += added
            var user = users[connection.process] ?? User(id: connection.process)
            if let index = user.places.firstIndex(where: { $0.address == connection.address }) {
                user.places[index].bytes += added
            } else {
                user.places.append(Place(address: connection.address, port: connection.port, bytes: added))
            }
            user.places.sort { $0.bytes > $1.bytes }
            users[connection.process] = user
        }
    }

    /// False for the iPhone talking to itself, which includes LocalDevVPN.
    static func isOutside(_ address: String) -> Bool {
        let text = address.lowercased()
        if text.isEmpty || text == "::" || text == "::1" || text == "0.0.0.0" { return false }
        if text.hasPrefix("127.") || text.hasPrefix("10.7.") || text.hasPrefix("fe80:") || text.hasPrefix("::ffff:127.") { return false }
        // The tunnel to the developer services has a made-up address in this range.
        if text.hasPrefix("fd") && text.contains(":") { return false }
        // Announcements to everyone on the Wi-Fi.
        if text.hasPrefix("ff") && text.contains(":") { return false }
        if let first = text.split(separator: ".").first.flatMap({ Int($0) }), first >= 224, text.contains(".") { return false }
        return !text.hasPrefix("unknown")
    }
}
