import XCTest

/// Uses the app like a person would and keeps a picture of every screen, in light and dark.
final class ScreenTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    override func record(_ issue: XCTIssue) {
        // What was on screen explains most failures.
        print("SCREEN AT FAILURE\n\(app.debugDescription)\nEND OF SCREEN")
        super.record(issue)
    }

    func testSetup() {
        inLightAndDark { look in
            launch(arguments: ["-setupFinished", "NO"])
            XCTAssertTrue(app.staticTexts["Set up Pocketknife"].waitForExistence(timeout: 20))
            keep("\(look)-setup")
        }
        // Without the argument, so that finishing setup can be saved.
        launch(arguments: [])
        XCTAssertTrue(app.buttons["Do this later"].waitForExistence(timeout: 20))
        app.buttons["Do this later"].tap()
        XCTAssertTrue(app.staticTexts["Tools"].waitForExistence(timeout: 10))
    }

    func testTools() {
        inLightAndDark { look in
            launch()
            XCTAssertTrue(app.staticTexts["Tools"].waitForExistence(timeout: 20))
            sleep(6)
            keep("\(look)-tools")
            app.buttons["Hide map"].tap()
            XCTAssertTrue(app.buttons["Show map"].waitForExistence(timeout: 5))
            keep("\(look)-tools-closed")
            app.buttons["Show map"].tap()
            XCTAssertTrue(app.buttons["Hide map"].waitForExistence(timeout: 5))
        }
    }

    func testLocation() {
        inLightAndDark { look in
            launch()
            openLocation()
            XCTAssertTrue(app.staticTexts["Where to?"].waitForExistence(timeout: 10))
            sleep(4)
            tapMap(x: 0.5, y: 0.42)
            XCTAssertTrue(app.buttons["Set location"].waitForExistence(timeout: 10))
            sleep(4)
            keep("\(look)-spot")
            let save = app.buttons["Save this place"]
            if save.exists { save.tap() }

            app.buttons["Route"].firstMatch.tap()
            sleep(1)
            tapMap(x: 0.7, y: 0.35)
            if app.staticTexts["Start where?"].waitForExistence(timeout: 3) { tapMap(x: 0.3, y: 0.45) }
            XCTAssertTrue(app.buttons["Start moving"].waitForExistence(timeout: 30))
            sleep(4)
            keep("\(look)-route")
            app.buttons["Save this route"].tap()

            app.buttons["Saved"].firstMatch.tap()
            XCTAssertTrue(app.staticTexts["Places"].waitForExistence(timeout: 5))
            sleep(1)
            keep("\(look)-saved")

            app.buttons["Back to Tools"].tap()
            XCTAssertTrue(app.staticTexts["Tools"].waitForExistence(timeout: 5))
        }
    }

    func testSettings() {
        inLightAndDark { look in
            launch()
            app.tabBars.buttons["Settings"].tap()
            XCTAssertTrue(app.staticTexts["Connection"].waitForExistence(timeout: 10))
            keep("\(look)-settings")
            app.buttons["Pair this iPhone"].tap()
            XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 5))
            sleep(1)
            keep("\(look)-pairing")
            app.buttons["Close"].tap()
            app.swipeUp()
            keep("\(look)-settings-bottom")
            app.buttons["Credits and licenses"].tap()
            XCTAssertTrue(app.staticTexts["Credits"].waitForExistence(timeout: 5))
            keep("\(look)-credits")
        }
    }

    // MARK: - Helpers

    private func inLightAndDark(_ body: (String) -> Void) {
        for (appearance, look) in [(XCUIDevice.Appearance.light, "light"), (.dark, "dark")] {
            XCUIDevice.shared.appearance = appearance
            body(look)
            app.terminate()
        }
    }

    /// Launch arguments win over anything the app saves, so only settings the test never changes go here.
    private func launch(arguments: [String] = ["-setupFinished", "YES"]) {
        app.launchArguments = arguments
        app.launch()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.buttons["Allow While Using App"]
        if arguments.last == "YES", allow.waitForExistence(timeout: 4) { allow.tap() }
    }

    private func openLocation() {
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Put your iPhone anywhere")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 20))
        card.tap()
    }

    private func tapMap(x: CGFloat, y: CGFloat) {
        app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)).tap()
    }

    private func keep(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        print("SCREEN \(name)\n\(app.debugDescription)\nEND OF SCREEN")
    }
}
