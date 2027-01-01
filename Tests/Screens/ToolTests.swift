import XCTest

/// Opens every tool with made-up readings, uses it, and keeps a picture in light and dark.
final class ToolScreenTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() { continueAfterFailure = false }

    override func record(_ issue: XCTIssue) {
        print("SCREEN AT FAILURE\n\(app.debugDescription)\nEND OF SCREEN")
        super.record(issue)
    }

    func testBattery() {
        open("Battery") {
            XCTAssertTrue(app.staticTexts["Holds 4,498 of its original 4,685 mAh"].waitForExistence(timeout: 10) || app.otherElements.matching(NSPredicate(format: "label CONTAINS '4,498'")).firstMatch.exists)
            XCTAssertTrue(has("Charging speed"))
            XCTAssertTrue(has("214"))
        }
    }

    func testPerformance() {
        open("Performance") {
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Safari'")).firstMatch.waitForExistence(timeout: 15), "MobileSafari goes by Safari")
            XCTAssertTrue(has("Home Screen"))
            sleep(4)
        }
    }

    func testConsole() {
        open("Console") {
            XCTAssertTrue(wait(for: "Loaded level"))
            app.buttons["Errors"].tap()
            XCTAssertTrue(wait(for: "get a fix in time"))
            XCTAssertFalse(has("Loaded level"))
            app.buttons["Everything"].tap()
            let field = app.textFields["Search the log"]
            field.tap()
            field.typeText("icon layout\n")
            XCTAssertTrue(wait(for: "Icon layout saved"))
            XCTAssertFalse(has("Loaded level"))
            app.buttons["Clear search"].tap()
            app.buttons["Pause"].tap()
            XCTAssertTrue(app.buttons["Continue"].waitForExistence(timeout: 5))
            app.buttons["Clear"].tap()
            XCTAssertTrue(wait(for: "Nothing here yet"), "New lines came in while it was paused")
            app.buttons["Continue"].tap()
            XCTAssertTrue(wait(for: "Loaded level"))
            app.buttons["Share the log"].tap()
            XCTAssertTrue(app.otherElements["ActivityListView"].waitForExistence(timeout: 15) || app.navigationBars["UIActivityContentView"].exists, "No share sheet")
        }
    }

    func testTraffic() {
        open("App traffic") {
            let kite = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Kite'")).firstMatch
            XCTAssertTrue(kite.waitForExistence(timeout: 15))
            kite.tap()
            XCTAssertTrue(wait(for: "192.0.2.10"))
        }
    }

    func testDiagnostics() {
        open("Diagnostics", title: "Deep diagnostics") {
            XCTAssertTrue(wait(for: "4,685 mAh"))
            XCTAssertTrue(wait(for: "MYW33LL/A"))
        }
    }

    func testIconSaver() {
        open("Icon saver") {
            let kite = app.buttons["Kite"]
            XCTAssertTrue(kite.waitForExistence(timeout: 15))
            kite.tap()
            app.buttons["Orbit"].tap()
            XCTAssertTrue(app.buttons["Save 2 icons"].waitForExistence(timeout: 5))
            app.buttons["Orbit"].tap()
            app.buttons["Save 1 icon"].tap()
            let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            let allow = springboard.buttons["Allow"]
            if allow.waitForExistence(timeout: 15) { allow.tap() }
            XCTAssertTrue(app.buttons["Saved to Photos"].waitForExistence(timeout: 30))
        }
    }

    func testWifiCheck() {
        open("Wi-Fi check") {
            XCTAssertTrue(wait(for: "5 devices on this Wi-Fi"))
            XCTAssertTrue(has("Living room TV"))
            XCTAssertTrue(app.buttons["Test the speed"].exists)
        }
    }

    func testAdBlocker() {
        open("Ad blocker") {
            XCTAssertTrue(wait(for: "Ads aren’t blocked"))
            app.buttons["Adult sites too"].tap()
            XCTAssertTrue(app.buttons["Adult sites too"].isSelected)
            app.buttons["Ads and trackers"].tap()
        }
        // All the way to the point where iOS has the profile.
        app.launch()
        answerLocation()
        openTile("Ad blocker")
        XCTAssertTrue(app.buttons["Turn on"].waitForExistence(timeout: 10))
        app.buttons["Turn on"].tap()
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        XCTAssertTrue(safari.wait(for: .runningForeground, timeout: 30), "Safari didn’t open")
        let allow = safari.buttons["Allow"]
        XCTAssertTrue(allow.waitForExistence(timeout: 30), "Safari doesn’t see a profile: \(safari.debugDescription)")
        allow.tap()
        let done = safari.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Profile Downloaded'")).firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 20), "\(safari.debugDescription)")
    }

    func testCleaners() {
        open("Metadata") { XCTAssertTrue(has("Choose a file")) }
        open("Photo cleaner") {
            app.buttons["Choose photos"].tap()
            // The simulator comes with a few sample photos.
            let photo = app.scrollViews.otherElements.images.firstMatch
            if photo.waitForExistence(timeout: 20) {
                photo.tap()
                let add = app.buttons["Add"]
                if add.waitForExistence(timeout: 5) { add.tap() }
                XCTAssertTrue(wait(for: "Hidden in this photo") || has("Nothing is hidden"), "The photo didn’t open")
            }
        }
    }

    func testAProblemCanBeRetried() {
        app.launchArguments = ["-setupFinished", "YES", "-locationMapShown", "NO"]
        app.launch()
        answerLocation()
        openTile("Battery")
        XCTAssertTrue(wait(for: "Pair this iPhone first"), "No explanation without a connection")
        app.buttons["Try again"].tap()
        XCTAssertTrue(wait(for: "Pair this iPhone first"))
        app.buttons["Back to Tools"].tap()
        XCTAssertTrue(app.staticTexts["Tools"].waitForExistence(timeout: 5))
    }

    // MARK: - Helpers

    private func open(_ tile: String, title: String? = nil, _ use: () -> Void) {
        for (appearance, look) in [(XCUIDevice.Appearance.light, "light"), (.dark, "dark")] {
            XCUIDevice.shared.appearance = appearance
            app.launchArguments = ["-setupFinished", "YES", "-simulatedPhone", "YES", "-locationMapShown", "NO"]
            app.launch()
            answerLocation()
            openTile(tile)
            XCTAssertTrue(app.staticTexts[title ?? tile].waitForExistence(timeout: 10))
            use()
            let picture = XCTAttachment(screenshot: app.screenshot())
            picture.name = "\(look)-\(tile)"
            picture.lifetime = .keepAlways
            add(picture)
            print("SCREEN \(look)-\(tile)\n\(app.debugDescription)\nEND OF SCREEN")
            app.terminate()
        }
    }

    private func openTile(_ tile: String) {
        let button = app.buttons[tile]
        XCTAssertTrue(button.waitForExistence(timeout: 20), "No tile for \(tile)")
        for _ in 0..<5 where !button.isHittable { app.swipeUp() }
        button.tap()
    }

    private func answerLocation() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.buttons["Allow While Using App"]
        if allow.waitForExistence(timeout: 3) { allow.tap() }
    }

    private func element(_ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    private func has(_ text: String) -> Bool { element(text).exists }
    private func wait(for text: String) -> Bool { element(text).waitForExistence(timeout: 15) }
}
