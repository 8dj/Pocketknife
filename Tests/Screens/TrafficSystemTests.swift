import XCTest

/// Only for a Mac whose own network settings lead to Pocketknife, which the Simulator takes over. That is as close
/// as it gets to the setting on a real iPhone.
final class TrafficSystemTests: XCTestCase {
    private let app = XCUIApplication()
    private let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")

    override func setUp() { continueAfterFailure = false }

    override func record(_ issue: XCTIssue) {
        print("SCREEN AT FAILURE\n\(app.state == .runningForeground ? app.debugDescription : safari.debugDescription)\nEND OF SCREEN")
        super.record(issue)
    }

    func testSafariGoesThroughIt() {
        app.launchArguments = ["-setupFinished", "YES", "-simulatedPhone", "YES", "-locationMapShown", "NO"]
        app.launch()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow While Using App"]
        if allow.waitForExistence(timeout: 3) { allow.tap() }
        let tile = app.buttons["App traffic"]
        _ = tile.waitForExistence(timeout: 20)
        for _ in 0..<8 where !(tile.exists && tile.isHittable) { app.swipeUp() }
        tile.tap()
        XCTAssertTrue(app.staticTexts["Ready"].waitForExistence(timeout: 15), "The setting isn’t noticed")
        app.buttons["Start"].tap()
        XCTAssertTrue(app.buttons["Stop"].waitForExistence(timeout: 10))

        load("http://example.com", shows: "Example Domain")
        load("https://www.iana.org/help/example-domains", shows: "Example Domains")
        app.activate()
        XCTAssertTrue(element("example.com").waitForExistence(timeout: 5) || element("Safari").waitForExistence(timeout: 10), "Safari went around it")
        app.buttons["Timeline"].tap()
        XCTAssertTrue(element("www.iana.org").waitForExistence(timeout: 10))
        XCTAssertTrue(element("example.com").exists)
        print("SCREEN light-Traffic of the system\n\(app.debugDescription)\nEND OF SCREEN")
        app.buttons["Stop"].tap()

        // Not listening, and then not even running.
        load("https://www.rfc-editor.org/about/", shows: "RFC Editor")
        app.terminate()
        load("https://www.ietf.org/about/", shows: "IETF")
    }

    private func load(_ address: String, shows text: String) {
        safari.open(URL(string: address)!)
        XCTAssertTrue(safari.wait(for: .runningForeground, timeout: 30))
        let page = safari.webViews.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        XCTAssertTrue(page.waitForExistence(timeout: 60), "\(address) didn’t load")
    }

    private func element(_ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }
}
