import Foundation
import XCTest

/// JIT and memory, with the debugger in phone.py.
final class DebugTests: XCTestCase {
    private let phone = FakePhone.shared

    override func setUp() { phone.behave("ok") }

    override func tearDown() {
        for _ in 0..<60 where Tunnel.alive > 0 { Thread.sleep(forTimeInterval: 0.05) }
        XCTAssertEqual(Tunnel.alive, 0, "A tunnel stayed open")
    }

    private var story: [String: Any] { phone.tell("jit") as? [String: Any] ?? [:] }

    func testAttachingIsEnoughOnOlderVersions() throws {
        let tunnel = try Tunnel()
        var started: UInt64 = 0
        let process = try DebugSession.run("com.example.dice", over: tunnel, started: { started = $0 })
        XCTAssertEqual(process, 777)
        XCTAssertEqual(started, 777)
        XCTAssertEqual(story["attached"] as? Int, 777)
        XCTAssertEqual(story["left"] as? Bool, true, "The debugger is still in there")
        XCTAssertEqual(story["keeps"] as? Bool, true, "A lost connection would kill the app")
        XCTAssertEqual(story["sums"] as? Bool, true)
        XCTAssertEqual(try AppControl.running(over: tunnel)[777], "Dice")
    }

    /// What the scripts do, step by step.
    func testAnAppGetsItsPages() throws {
        _ = try DebugSession.run("com.example.dice", over: Tunnel()) { session in
            try session.attach()
            let stop = try session.send("c")
            XCTAssertTrue(stop.contains("10:0100000000000000;"), stop)
            XCTAssertEqual(try session.send("m4000,4"), "a0013ed4")
            XCTAssertEqual(try session.send("_M104000,rx"), "105000000")
            try session.prepare(address: 0x1_0500_0000, size: 0x104000)
            XCTAssertEqual(try session.send("P0=0000000501000000;thread:2203;"), "OK")
            XCTAssertTrue(try session.send("c").contains("10:0000000000000000;"))
            XCTAssertTrue(session.isAttached)
            XCTAssertEqual(try session.send("D"), "OK")
            XCTAssertFalse(session.isAttached)
        }
        let pages = story["pages"] as? [Int] ?? []
        XCTAssertEqual(pages, (0..<65).map { 0x1_0500_0000 + $0 * 16_384 }, "Every page once, in order")
        XCTAssertEqual(story["sums"] as? Bool, true, "The sum after a packet was wrong")
        XCTAssertEqual(story["answer"] as? String, "0000000501000000")
    }

    func testManyPagesAtOnce() throws {
        _ = try DebugSession.run("com.example.dice", over: Tunnel()) { session in
            try session.attach()
            try session.prepare(address: 0x1_0000_0000, size: 1_000 * 16_384 + 1)
            try session.prepare(address: 0x1_0000_0000, size: 0)
        }
        XCTAssertEqual((story["pages"] as? [Int])?.count, 1_001)
    }

    func testARefusedAppIsNotLeftFrozen() throws {
        let tunnel = try Tunnel()
        phone.behave("deny")
        XCTAssertThrowsError(try DebugSession.run("com.example.dice", over: tunnel)) { XCTAssertEqual($0 as? JitError, .refused) }
        XCTAssertNil(try AppControl.running(over: tunnel)[777])
    }

    func testAClosedAppEndsIt() throws {
        phone.behave("odd")
        XCTAssertThrowsError(try DebugSession.run("com.example.dice", over: Tunnel()) { session in
            try session.attach()
            while true { _ = try session.send("c") }
        }) { XCTAssertEqual($0 as? JitError, .appClosed) }
    }

    func testMoreMemory() throws {
        let tunnel = try Tunnel()
        let process = try AppControl.open("com.example.kite", over: tunnel)
        XCTAssertEqual(process, 420, "It was running already")
        try AppControl.liftMemoryLimit(of: process, over: tunnel)
        XCTAssertEqual(phone.tell("unlimited") as? [Int], [420])
        phone.behave("deny")
        XCTAssertThrowsError(try AppControl.liftMemoryLimit(of: process, over: tunnel))
        phone.behave("ok")
        try AppControl.close(process, over: tunnel)
        XCTAssertNil(try AppControl.running(over: tunnel)[420])
    }

    func testHeartbeat() {
        let before = phone.tell("beats") as? Int ?? 0
        let heart = Heartbeat()
        heart.start()
        for _ in 0..<60 where (phone.tell("beats") as? Int ?? 0) < before + 3 { Thread.sleep(forTimeInterval: 0.05) }
        XCTAssertGreaterThanOrEqual(phone.tell("beats") as? Int ?? 0, before + 3)
        heart.stop()
        // Stopping it before it got anywhere has to work too.
        let short = Heartbeat()
        short.start()
        short.stop()
    }

    func testPackets() {
        XCTAssertEqual(DebugSession.packet("QStartNoAckMode"), "$QStartNoAckMode#b0")
        XCTAssertEqual(DebugSession.packet("D"), "$D#44")
        XCTAssertEqual(DebugSession.packet("\u{1}"), "$\u{1}#01")
        for stop in ["OK", "T11thread:1;", "S05", "T05"] { XCTAssertTrue(DebugSession.isStop(stop), stop) }
        for other in ["", "E01", "T", "Tzz", "W00", "X09"] { XCTAssertFalse(DebugSession.isStop(other), other) }
    }
}
