import XCTest
@testable import Pocketknife

final class CheckupTests: XCTestCase {
    func testTheReportSaysWhatIsLeft() throws {
        var report = CheckupReport()
        XCTAssertEqual(report.title, "Check every part")
        XCTAssertEqual(report.left.count, 12)
        for test in CheckupTest.allCases.prefix(7) { report.note(test, isGood: true, note: "not shown") }
        XCTAssertEqual(report.title, "7 good so far")
        report.note(.speakers, isGood: false, note: "The main speaker is quiet or silent")
        XCTAssertEqual(report.title, "6 good, 1 problem")
        XCTAssertEqual(report.summary, "The main speaker is quiet or silent. 5 tests left.")
        XCTAssertNil(report.entry(for: .screen)?.note)
        for test in report.left { report.note(test, isGood: true) }
        XCTAssertEqual(report.summary, "The main speaker is quiet or silent. All tests are done.")
        report.note(.speakers, isGood: true)
        XCTAssertEqual(report.title, "Everything works")

        let defaults = try XCTUnwrap(UserDefaults(suiteName: "checkup-test"))
        defer { defaults.removePersistentDomain(forName: "checkup-test") }
        report.save(to: defaults)
        XCTAssertEqual(CheckupReport.load(from: defaults), report)
    }

    func testAFastFingerSkipsNothing() {
        var grid = TouchGrid(columns: 6, rows: 12)
        grid.touch(x: 0.01, y: 0.04)
        grid.touch(x: 0.99, y: 0.04)
        XCTAssertEqual(grid.left, 72 - 6, "The squares between two touches count")
        grid.lift()
        grid.touch(x: 0.01, y: 0.99)
        XCTAssertEqual(grid.left, 72 - 7, "Lifting the finger and putting it elsewhere drew a line")
        grid.touch(x: 1.4, y: -3)
        grid.lift()
        for row in 0..<12 {
            grid.touch(x: 0, y: (Double(row) + 0.5) / 12)
            grid.touch(x: 1, y: (Double(row) + 0.5) / 12)
            grid.lift()
        }
        XCTAssertEqual(grid.left, 0)
    }
}
