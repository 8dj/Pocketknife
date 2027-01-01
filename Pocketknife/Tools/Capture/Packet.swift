import Foundation

/// One packet that went over the network, cut down to what people want to know.
struct Packet {
    enum Transport: UInt8 { case tcp = 6, udp = 17 }

    struct End: Hashable {
        let address: String
        let port: UInt16
    }

    /// From the IP header on.
    let bytes: [UInt8]
    let source: End
    let target: End
    let transport: Transport
    private let payloadStart: Int

    var payload: ArraySlice<UInt8> { bytes[payloadStart...] }

    /// Nil for anything that isn't TCP or UDP. `frame` may start with the header of the network it was on.
    init?(frame: [UInt8]) {
        guard let start = Self.ipStart(in: frame) else { return nil }
        let bytes = start == 0 ? frame : Array(frame[start...])
        let header: Int, kind: UInt8, from: ArraySlice<UInt8>, to: ArraySlice<UInt8>
        if bytes[0] >> 4 == 4 {
            header = Int(bytes[0] & 15) * 4
            // Later parts of a cut up packet have no ports.
            guard header >= 20, bytes.count >= header, bytes[6] & 0x1F == 0, bytes[7] == 0 else { return nil }
            (kind, from, to) = (bytes[9], bytes[12..<16], bytes[16..<20])
        } else {
            header = 40
            guard bytes.count >= header else { return nil }
            (kind, from, to) = (bytes[6], bytes[8..<24], bytes[24..<40])
        }
        guard let transport = Transport(rawValue: kind), bytes.count >= header + 8 else { return nil }
        let length = transport == .udp ? 8 : bytes.count > header + 12 ? Int(bytes[header + 12] >> 4) * 4 : 0
        guard length >= 8, bytes.count >= header + length else { return nil }
        self.bytes = bytes
        self.transport = transport
        source = End(address: Self.text(from), port: UInt16(bytes[header]) << 8 | UInt16(bytes[header + 1]))
        target = End(address: Self.text(to), port: UInt16(bytes[header + 2]) << 8 | UInt16(bytes[header + 3]))
        payloadStart = header + length
    }

    /// Wi-Fi frames have 14 bytes in front, tunnels have 4 or none.
    private static func ipStart(in frame: [UInt8]) -> Int? {
        func isIP(_ place: Int) -> Bool {
            guard frame.count >= place + 20 else { return false }
            return frame[place] >> 4 == 4 && frame[place] & 15 >= 5 || frame[place] >> 4 == 6 && frame.count >= place + 40
        }
        if frame.count > 14, frame[12] == 0x08 && frame[13] == 0 || frame[12] == 0x86 && frame[13] == 0xDD, isIP(14) { return 14 }
        if isIP(0) { return 0 }
        if frame.count > 4, frame[0] == 0, isIP(4) { return 4 }
        return nil
    }

    static func text(_ address: ArraySlice<UInt8>) -> String {
        if address.count == 4 { return address.map(String.init).joined(separator: ".") }
        var bytes = Array(address), text = [CChar](repeating: 0, count: 46)
        guard inet_ntop(AF_INET6, &bytes, &text, 46) != nil else { return "?" }
        return String(cString: text)
    }
}

// MARK: - Names

extension Packet {
    /// The name in the first message of a TLS connection. It is the last thing that isn't encrypted.
    var serverName: String? {
        guard transport == .tcp else { return nil }
        var reader = Reader(payload)
        // A record with a handshake, which is a ClientHello.
        guard reader.byte() == 22, reader.skip(4), reader.byte() == 1, reader.skip(3 + 2 + 32) else { return nil }
        guard let session = reader.byte(), reader.skip(Int(session)), let ciphers = reader.short(), reader.skip(Int(ciphers)),
              let compressions = reader.byte(), reader.skip(Int(compressions)), reader.short() != nil else { return nil }
        while let kind = reader.short(), let length = reader.short() {
            guard kind == 0 else {
                guard reader.skip(Int(length)) else { return nil }
                continue
            }
            guard reader.short() != nil, reader.byte() == 0, let count = reader.short(), let name = reader.bytes(Int(count)) else { return nil }
            return Self.host(String(decoding: name, as: UTF8.self))
        }
        return nil
    }

    /// The addresses in an answer from a name server, and the name somebody asked for.
    var namedAddresses: (name: String, addresses: [String])? {
        guard transport == .udp, source.port == 53 else { return nil }
        let message = Array(payload)
        var reader = Reader(message[...])
        guard reader.skip(2), let flags = reader.short(), flags & 0x8000 != 0, flags & 15 == 0, reader.short() == 1,
              let answers = reader.short(), reader.skip(4), let name = reader.name(), reader.skip(4) else { return nil }
        var addresses: [String] = []
        for _ in 0..<answers {
            guard reader.name() != nil, let kind = reader.short(), reader.skip(6), let length = reader.short(), let data = reader.bytes(Int(length)) else { break }
            if kind == 1 && data.count == 4 || kind == 28 && data.count == 16 { addresses.append(Self.text(data)) }
        }
        return addresses.isEmpty ? nil : Self.host(name).map { ($0, addresses) }
    }

    /// Strangers choose these names, so only ordinary letters get through.
    private static func host(_ name: String) -> String? {
        let allowed = name.utf8.allSatisfy { (48...57).contains($0) || (97...122).contains($0 | 32) || $0 == 45 || $0 == 46 || $0 == 95 }
        return allowed && !name.isEmpty && name.utf8.count < 254 ? name.lowercased() : nil
    }

    /// Reads forward and never past the end.
    private struct Reader {
        private let all: ArraySlice<UInt8>
        private var at: Int

        init(_ bytes: ArraySlice<UInt8>) {
            all = bytes
            at = bytes.startIndex
        }

        mutating func bytes(_ count: Int) -> ArraySlice<UInt8>? {
            guard count >= 0, all.endIndex - at >= count else { return nil }
            defer { at += count }
            return all[at..<at + count]
        }

        mutating func skip(_ count: Int) -> Bool { bytes(count) != nil }
        mutating func byte() -> UInt8? { bytes(1)?.first }
        mutating func short() -> UInt16? { bytes(2).map { UInt16($0[$0.startIndex]) << 8 | UInt16($0[$0.startIndex + 1]) } }

        /// Names in DNS messages may point back to earlier ones. A name that points to itself has to end too.
        mutating func name() -> String? {
            var parts: [String] = [], jumps = 0, end: Int?
            while let length = byte() {
                if length == 0 { at = end ?? at; return parts.joined(separator: ".") }
                if length & 0xC0 == 0xC0 {
                    guard let low = byte(), jumps < 10 else { return nil }
                    end = end ?? at
                    jumps += 1
                    at = all.startIndex + (Int(length & 0x3F) << 8 | Int(low))
                    guard at < all.endIndex else { return nil }
                    continue
                }
                guard let part = bytes(Int(length)), parts.count < 128 else { return nil }
                parts.append(String(decoding: part, as: UTF8.self))
            }
            return nil
        }
    }
}

// MARK: - File

/// The file Wireshark and every other network tool opens.
enum CaptureFile {
    /// Packets start at their IP header, so the kind of network is "raw".
    static let head: [UInt8] = [little(0xA1B2C3D4), [2, 0, 4, 0], little(0), little(0), little(262_144), little(101)].flatMap { $0 }

    static func entry(_ packet: [UInt8], seconds: UInt32, microseconds: UInt32) -> [UInt8] {
        let size = UInt32(packet.count)
        return [seconds, microseconds, size, size].flatMap(little) + packet
    }

    private static func little(_ value: UInt32) -> [UInt8] { withUnsafeBytes(of: value.littleEndian, Array.init) }
}
