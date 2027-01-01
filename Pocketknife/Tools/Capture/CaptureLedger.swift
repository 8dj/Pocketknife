import Foundation

/// Sorts packets into connections: which process talks to whom, and how much.
struct CaptureLedger {
    struct Row: Identifiable, Equatable {
        let process: String
        let host: String
        let port: UInt16
        let kind: String
        var bytes: UInt64

        var id: String { "\(process) \(host) \(port) \(kind)" }
    }

    enum Failure: LocalizedError {
        case loop

        var errorDescription: String? {
            "This iPhone puts Pocketknife’s own connection into the capture as well, and that would never end. So it was stopped, and can’t work here."
        }
    }

    private(set) var packets = 0
    private(set) var bytes: UInt64 = 0
    /// Packets of our own connection to this iPhone. Each one that is captured makes more of them.
    private(set) var own = 0
    private var connections: [Key: UInt64] = [:]
    private var names: [String: String] = [:]
    /// This iPhone's own addresses, to tell who the other side is.
    private let mine: Set<String>

    private struct Key: Hashable {
        let process: String
        let end: Packet.End
        let transport: Packet.Transport
    }

    init(mine: Set<String>) { self.mine = mine }

    /// Returns false for packets that don't belong into the capture.
    mutating func add(_ packet: Packet, process: String) throws -> Bool {
        if Self.isOwn(packet) {
            own += 1
            if own > 3_000, own > packets * 9 { throw Failure.loop }
            return false
        }
        packets += 1
        bytes += UInt64(packet.bytes.count)
        let isIncoming = mine.contains(packet.target.address) || !mine.contains(packet.source.address) && packet.source.port < packet.target.port
        let other = isIncoming ? packet.source : packet.target
        connections[Key(process: process, end: other, transport: packet.transport), default: 0] += UInt64(packet.bytes.count)
        if let found = packet.namedAddresses { for address in found.addresses { names[address] = found.name } }
        if let name = packet.serverName { names[packet.target.address] = name }
        return true
    }

    /// Everything between Pocketknife and LocalDevVPN has this address on one side.
    private static func isOwn(_ packet: Packet) -> Bool { packet.source.address == Tunnel.address || packet.target.address == Tunnel.address }

    /// The busiest first. Several addresses behind one name are one row.
    var rows: [Row] {
        var rows: [String: Row] = [:]
        for (key, bytes) in connections {
            let row = Row(process: key.process, host: names[key.end.address] ?? key.end.address, port: key.end.port, kind: Self.kind(key), bytes: bytes)
            rows[row.id, default: Row(process: row.process, host: row.host, port: row.port, kind: row.kind, bytes: 0)].bytes += bytes
        }
        return rows.values.sorted { ($0.bytes, $1.id) > ($1.bytes, $0.id) }
    }

    private static func kind(_ key: Key) -> String {
        switch (key.transport, key.end.port) {
        case (.tcp, 443), (.tcp, 993), (.tcp, 5223), (.tcp, 853): return "TLS"
        case (.udp, 443): return "QUIC"
        case (.tcp, 80): return "HTTP"
        case (_, 53): return "DNS"
        case (.udp, 5353): return "Bonjour"
        case (.tcp, _): return "TCP"
        case (.udp, _): return "UDP"
        }
    }
}
