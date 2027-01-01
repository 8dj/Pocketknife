import Foundation
import XCTest

final class CaptureTests: XCTestCase {
    private let phone = FakePhone.shared

    override func setUp() { phone.behave("ok") }

    override func tearDown() {
        for _ in 0..<60 where Tunnel.alive > 0 { Thread.sleep(forTimeInterval: 0.05) }
        XCTAssertEqual(Tunnel.alive, 0, "A tunnel stayed open")
    }

    func testCapturing() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).pcap")
        defer { try? FileManager.default.removeItem(at: file) }
        var last = CaptureState()
        for try await state in CaptureFeed.states(writingTo: file, mine: ["192.168.1.24"]) {
            last = state
            // Some more arrive that no state tells about anymore.
            if state.packets > 12 { try await Task.sleep(nanoseconds: 200_000_000); break }
        }
        for _ in 0..<60 where Tunnel.alive > 0 { Thread.sleep(forTimeInterval: 0.05) }
        XCTAssertEqual(last.rows.map(\.id), ["MobileSafari 1.1.1.1 443 TLS", "Kite 93.184.216.34 443 TLS"])
        XCTAssertEqual(last.bytes, last.rows.reduce(0) { $0 + $1.bytes })

        // The file is read again the way other tools do it.
        let data = [UInt8](try Data(contentsOf: file))
        XCTAssertEqual(Array(data.prefix(4)), [0xD4, 0xC3, 0xB2, 0xA1])
        XCTAssertEqual(data[20], 101)
        var at = 24, sizes: [Int] = []
        while at < data.count {
            let length = (0..<4).reduce(0) { $0 | Int(data[at + 8 + $1]) << (8 * $1) }
            sizes.append(length)
            XCTAssertEqual(data[at + 16], 0x45, "A packet has to start with its IP header")
            at += 16 + length
        }
        XCTAssertEqual(at, data.count, "The file ends in the middle of a packet")
        XCTAssertGreaterThan(sizes.count, last.packets, "The newest packets never got to the file")
        XCTAssertEqual(Array(sizes.prefix(2)), [80, 440])
    }

    func testOnlyRealPacketsGetThrough() {
        let good = tcp([10, 0, 0, 2], 50_000, [1, 2, 3, 4], 443, Array("hello".utf8))
        for (front, name) in [([UInt8](), "raw"), ([0, 0, 0, 2], "tunnel"), (Array(repeating: 7, count: 12) + [8, 0], "Wi-Fi")] {
            let packet = Packet(frame: front + good)
            XCTAssertEqual(packet?.source, .init(address: "10.0.0.2", port: 50_000), name)
            XCTAssertEqual(packet?.target, .init(address: "1.2.3.4", port: 443), name)
            XCTAssertEqual(packet.map { Array($0.payload) }, Array("hello".utf8), name)
        }
        // Cut off anywhere, it must not crash.
        for count in 0..<good.count { if let packet = Packet(frame: Array(good.prefix(count))) { _ = (packet.serverName, packet.namedAddresses, packet.payload.count) } }
        for _ in 0..<20_000 {
            let noise = (0..<Int.random(in: 0...120)).map { _ in UInt8.random(in: 0...255) }
            for frame in [noise, join([0x45], noise), join([0x60], noise), join(Array(good.prefix(40)), noise)] {
                if let packet = Packet(frame: frame) { _ = (packet.serverName, packet.namedAddresses, packet.payload.count) }
            }
        }
        let six = join([0x60, 0, 0, 0, 0, 8, 17, 64], [0x20, 1, 0x0D, 0xB8], zeros(11), [1], zeros(15), [1], [0, 53, 200, 0, 0, 8, 0, 0])
        XCTAssertEqual(Packet(frame: six)?.source, .init(address: "2001:db8::1", port: 53))
        XCTAssertEqual(Packet(frame: six)?.target.address, "::1")
    }

    func testNames() throws {
        let hello = clientHello("Ads.Example.com")
        XCTAssertEqual(Packet(frame: tcp([10, 0, 0, 2], 50_000, [1, 2, 3, 4], 443, hello))?.serverName, "ads.example.com")
        XCTAssertNil(Packet(frame: tcp([10, 0, 0, 2], 50_000, [1, 2, 3, 4], 443, clientHello("bad\u{1B}[31m.com")))?.serverName)
        for count in 0..<hello.count { XCTAssertNil(Packet(frame: tcp([10, 0, 0, 2], 50_000, [1, 2, 3, 4], 443, Array(hello.prefix(count))))?.serverName) }

        let answer = join(
            [0, 1, 0x81, 0x80, 0, 1, 0, 2, 0, 0, 0, 0], [3], Array("www".utf8), [7], Array("example".utf8), [3], Array("com".utf8), [0, 0, 1, 0, 1],
            [0xC0, 12, 0, 5, 0, 1, 0, 0, 0, 60, 0, 6, 3], Array("cdn".utf8), [0xC0, 16],
            [0xC0, 45, 0, 1, 0, 1, 0, 0, 0, 60, 0, 4, 9, 8, 7, 6]
        )
        let found = try XCTUnwrap(Packet(frame: udp([8, 8, 8, 8], 53, [10, 0, 0, 2], 50_001, answer))?.namedAddresses)
        XCTAssertEqual(found.name, "www.example.com", "The name that was asked for, not the one of the machine")
        XCTAssertEqual(found.addresses, ["9.8.7.6"])
        // A name that points to itself.
        let loop: [UInt8] = [0, 1, 0x81, 0x80, 0, 1, 0, 1, 0, 0, 0, 0, 0xC0, 12, 0, 1, 0, 1]
        XCTAssertNil(Packet(frame: udp([8, 8, 8, 8], 53, [10, 0, 0, 2], 50_001, loop))?.namedAddresses)

        var ledger = CaptureLedger(mine: ["10.0.0.2"])
        func add(_ frame: [UInt8], _ process: String) throws { XCTAssertTrue(try ledger.add(XCTUnwrap(Packet(frame: frame)), process: process)) }
        try add(tcp([10, 0, 0, 2], 50_000, [9, 8, 7, 6], 443, []), "Kite")
        XCTAssertEqual(ledger.rows.map(\.host), ["9.8.7.6"])
        try add(udp([8, 8, 8, 8], 53, [10, 0, 0, 2], 50_001, answer), "mDNSResponder")
        try add(tcp([9, 8, 7, 6], 443, [10, 0, 0, 2], 50_000, [UInt8](repeating: 1, count: 500)), "Kite")
        XCTAssertEqual(ledger.rows.first, .init(process: "Kite", host: "www.example.com", port: 443, kind: "TLS", bytes: 580), "Both directions are one connection")
        XCTAssertEqual(ledger.rows.last?.kind, "DNS")
    }

    func testALoopIsStopped() throws {
        var ledger = CaptureLedger(mine: ["10.7.1.1"])
        let own = try XCTUnwrap(Packet(frame: tcp([10, 7, 0, 1], 49_152, [10, 7, 1, 1], 50_000, [1])))
        let other = try XCTUnwrap(Packet(frame: tcp([10, 0, 0, 2], 50_000, [1, 2, 3, 4], 443, [1])))
        for _ in 0..<400 { XCTAssertTrue(try ledger.add(other, process: "Kite")) }
        for _ in 0..<3_600 { XCTAssertFalse(try ledger.add(own, process: "Pocketknife")) }
        XCTAssertEqual(ledger.packets, 400)
        XCTAssertThrowsError(try { while true { _ = try ledger.add(own, process: "Pocketknife") } }())
        XCTAssertLessThan(ledger.own, 3_700)
    }

    // MARK: - Making packets

    private func join(_ parts: [UInt8]...) -> [UInt8] { parts.flatMap { $0 } }
    private func zeros(_ count: Int) -> [UInt8] { [UInt8](repeating: 0, count: count) }
    private func two(_ value: Int) -> [UInt8] { [UInt8(value >> 8), UInt8(value & 255)] }

    private func ip(_ from: [UInt8], _ to: [UInt8], _ kind: UInt8, _ rest: [UInt8]) -> [UInt8] {
        join([0x45, 0], two(20 + rest.count), [0, 1, 0x40, 0, 64, kind, 0, 0], from, to, rest)
    }

    private func tcp(_ from: [UInt8], _ fromPort: Int, _ to: [UInt8], _ toPort: Int, _ payload: [UInt8]) -> [UInt8] {
        ip(from, to, 6, join(two(fromPort), two(toPort), [0, 0, 0, 1, 0, 0, 0, 1, 0x50, 0x18, 1, 0, 0, 0, 0, 0], payload))
    }

    private func udp(_ from: [UInt8], _ fromPort: Int, _ to: [UInt8], _ toPort: Int, _ payload: [UInt8]) -> [UInt8] {
        ip(from, to, 17, join(two(fromPort), two(toPort), two(8 + payload.count), [0, 0], payload))
    }

    private func clientHello(_ name: String) -> [UInt8] {
        func long(_ bytes: [UInt8]) -> [UInt8] { join(two(bytes.count), bytes) }
        let host = long(join([0], long(Array(name.utf8))))
        let extensions = join([0, 10], long([0, 2, 0, 29]), [0, 0], long(host))
        let body = join([3, 3], [UInt8](repeating: 9, count: 32), [0], long([0x13, 1]), [1, 0], long(extensions))
        return join([22, 3, 1], long(join([1, 0], long(body))))
    }
}
