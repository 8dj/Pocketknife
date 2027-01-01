import Foundation

/// The addresses of a home network.
struct Subnet: Equatable {
    let address: UInt32
    let mask: UInt32

    init?(address: String, mask: String) {
        guard let address = Self.number(address), let mask = Self.number(mask) else { return nil }
        self.address = address
        self.mask = mask
    }

    /// Everyone else who could be on it. Large networks are cut down to the part around this iPhone.
    var neighbors: [String] {
        let usable = max(mask, 0xFFFF_FC00)
        let first = address & usable, last = first | ~usable
        guard last > first + 1 else { return [] }
        return (first + 1..<last).filter { $0 != address }.map(Self.text)
    }

    static func number(_ text: String) -> UInt32? {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false).compactMap { UInt8($0) }
        guard parts.count == 4, text.filter({ $0 == "." }).count == 3 else { return nil }
        return parts.reduce(0) { $0 << 8 | UInt32($1) }
    }

    static func text(_ number: UInt32) -> String {
        [24, 16, 8, 0].map { String(number >> UInt32($0) & 0xFF) }.joined(separator: ".")
    }
}

/// The smallest message there is: "are you there?"
enum Ping {
    static func request(identifier: UInt16, number: UInt16) -> [UInt8] {
        var packet: [UInt8] = [8, 0, 0, 0] + bytes(identifier) + bytes(number) + Array("pocketknife".utf8)
        let sum = bytes(checksum(packet))
        packet[2] = sum[0]
        packet[3] = sum[1]
        return packet
    }

    /// True for an answer to one of these. iOS leaves the address label in front of the message.
    static func isAnswer(_ packet: [UInt8]) -> Bool {
        let start = packet.first.map { $0 >> 4 == 4 ? Int($0 & 0xF) * 4 : 0 } ?? 0
        return packet.count >= start + 8 && packet[start] == 0 && packet[start + 1] == 0
    }

    static func checksum(_ packet: [UInt8]) -> UInt16 {
        var sum: UInt32 = 0
        for index in stride(from: 0, to: packet.count, by: 2) {
            sum += UInt32(packet[index]) << 8 | (index + 1 < packet.count ? UInt32(packet[index + 1]) : 0)
        }
        while sum >> 16 != 0 { sum = sum & 0xFFFF + sum >> 16 }
        return ~UInt16(sum)
    }

    private static func bytes(_ value: UInt16) -> [UInt8] { [UInt8(value >> 8), UInt8(value & 0xFF)] }
}

/// Adds up what has come through, and gives the speed once it has settled.
struct SpeedMeter {
    private var samples: [(time: Double, bytes: Int64)] = []
    /// Connections start slowly, so the first moments don't count.
    let warmUp: Double

    init(warmUp: Double = 1) { self.warmUp = warmUp }

    mutating func add(bytes: Int64, at time: Double) {
        samples.append((time, (samples.last?.bytes ?? 0) + bytes))
    }

    /// In megabits a second.
    var speed: Double? {
        guard let last = samples.last else { return nil }
        let start = samples.first { $0.time >= warmUp } ?? samples[0]
        guard last.time - start.time > 0.3 else { return nil }
        return Double(last.bytes - start.bytes) * 8 / (last.time - start.time) / 1_000_000
    }

    static func verdict(download: Double) -> String {
        switch download {
        case ..<1: return "Hardly usable"
        case ..<5: return "Enough for messages and music"
        case ..<15: return "Enough for video calls and HD video"
        case ..<50: return "Enough for 4K video"
        default: return "Fast enough for 4K video and games"
        }
    }
}

extension Collection where Element == Double {
    var median: Double? {
        guard !isEmpty else { return nil }
        let sorted = sorted(), middle = count / 2
        return count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }
}
