import XCTest
@testable import Pocketknife

/// Runs StikDebug's scripts with a debugger that plays an app.
final class JitTests: XCTestCase {
    private final class FakeDebugger: Debugger {
        let process: UInt64 = 777
        var stops: [String]
        var commands: [String] = []
        var prepared: [(UInt64, UInt64)] = []

        init(stops: [String]) { self.stops = stops }

        func send(_ command: String) throws -> String {
            commands.append(command)
            if command.hasPrefix("vAttach") { return "T11thread:2203;" }
            if command == "c" {
                guard !stops.isEmpty else { throw JitError.appClosed }
                return stops.removeFirst()
            }
            if command.hasPrefix("m") { return brk }
            return command.hasPrefix("_M") ? "104d00000" : "OK"
        }

        var brk = "a0013ed4"

        func prepare(address: UInt64, size: UInt64) throws { prepared.append((address, size)) }
    }

    private func stop(x0: UInt64, x1: UInt64, x16: UInt64) -> String {
        func little(_ value: UInt64) -> String { withUnsafeBytes(of: value.littleEndian) { $0.map { String(format: "%02x", $0) }.joined() } }
        return "T05thread:2203;00:\(little(x0));01:\(little(x1));10:\(little(x16));20:\(little(0x1_0000_4000));metype:6;"
    }

    func testTheUniversalScriptGivesMemoryAndLeaves() throws {
        let debugger = FakeDebugger(stops: [stop(x0: 0, x1: 0x40000, x16: 1), stop(x0: 0x1_2345_4000, x1: 0x8000, x16: 1), stop(x0: 0, x1: 0, x16: 0)])
        var log: [String] = []
        try JitScript.universal.run(with: debugger) { log.append($0) }
        XCTAssertEqual(debugger.commands.first, "vAttach;309")
        XCTAssertEqual(debugger.commands.last, "D")
        XCTAssertEqual(debugger.prepared.map(\.0), [0x1_04D0_0000, 0x1_2345_4000], "Addresses have to survive JavaScript")
        XCTAssertEqual(debugger.prepared.map(\.1), [0x40000, 0x8000])
        XCTAssertTrue(debugger.commands.contains("_M40000,rx"))
        XCTAssertTrue(debugger.commands.contains("P0=0000d00401000000;thread:2203;"), "The app never learns where its memory is: \(debugger.commands)")
        XCTAssertTrue(log.contains("pid = 777"), "\(log)")
    }

    func testAClosedAppEndsTheScript() {
        let debugger = FakeDebugger(stops: [stop(x0: 0, x1: 0x4000, x16: 1)])
        XCTAssertThrowsError(try JitScript.universal.run(with: debugger) { _ in }) { XCTAssertEqual($0 as? JitError, .appClosed) }
    }

    func testEveryScriptIsThereAndMakesSense() throws {
        for script in JitScript.allCases {
            XCTAssertGreaterThan(try XCTUnwrap(script.source, script.rawValue).count, 500)
            let debugger = FakeDebugger(stops: [])
            debugger.brk = "200d20d4" // brk #0x69, which the older scripts wait for
            XCTAssertThrowsError(try script.run(with: debugger) { _ in }, script.rawValue) { XCTAssertEqual($0 as? JitError, .appClosed, "\(script): \($0)") }
            XCTAssertEqual(debugger.commands.first, "vAttach;309", script.rawValue)
        }
    }

    func testWhichIPhonesNeedAScript() {
        for (device, major, needs) in [
            ("iPhone17,2", 27, true), ("iPhone17,2", 26, true), ("iPhone17,2", 18, false), ("iPhone14,2", 26, true), ("iPhone13,4", 26, false),
            ("iPhone13,4", 27, true), ("iPhone14,10", 26, true), ("iPad8,11", 27, false), ("iPad8,12", 27, false), ("iPad8,9", 27, true),
            ("iPad14,4", 26, false), ("iPad14,5", 26, true), ("iPod9,1", 26, false), ("arm64", 27, false)
        ] { XCTAssertEqual(JitSupport.needsScript(device: device, major: major), needs, "\(device) on \(major)") }
        XCTAssertEqual(JitScript.known(for: "UTM"), .legacy)
        XCTAssertNil(JitScript.known(for: "Kite"))
    }
}
