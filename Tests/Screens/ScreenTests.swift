import XCTest

/// Walks through the app like a person would and keeps a picture of every screen.
final class ScreenTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.resetAuthorizationStatus(for: .location)
        addUIInterruptionMonitor(withDescription: "Permissions") { alert in
            for title in ["Allow While Using App", "Allow", "OK"] where alert.buttons[title].exists {
                alert.buttons[title].tap()
                return true
            }
            return false
        }
    }

    func testLight() { walkThrough(.light, name: "light") }
    func testDark() { walkThrough(.dark, name: "dark") }

    private func walkThrough(_ appearance: XCUIDevice.Appearance, name: String) {
        XCUIDevice.shared.appearance = appearance
        app.launchArguments = ["-setupFinished", "NO", "-locationMapShown", "YES"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Set up Pocketknife"].waitForExistence(timeout: 20))
        keep("\(name)-1-setup")
        app.terminate()

        app.launchArguments = ["-setupFinished", "YES", "-locationMapShown", "YES"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Tools"].waitForExistence(timeout: 20))
        allowLocation()
        sleep(6)
        keep("\(name)-2-tools")
        app.buttons["Hide map"].tap()
        XCTAssertTrue(app.buttons["Show map"].waitForExistence(timeout: 5))
        keep("\(name)-3-tools-closed")
        app.buttons["Show map"].tap()

        app.buttons["Location, Put your iPhone anywhere"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Where to?"].waitForExistence(timeout: 10))
        sleep(4)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.42)).tap()
        XCTAssertTrue(app.buttons["Set location"].waitForExistence(timeout: 10))
        sleep(4)
        keep("\(name)-4-spot")
        app.buttons["Save this place"].tap()

        app.buttons["Route"].firstMatch.tap()
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.35)).tap()
        if app.staticTexts["Start where?"].waitForExistence(timeout: 3) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.45)).tap()
        }
        XCTAssertTrue(app.buttons["Start moving"].waitForExistence(timeout: 30))
        sleep(4)
        keep("\(name)-5-route")
        app.buttons["Save this route"].tap()

        app.buttons["Saved"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Places"].waitForExistence(timeout: 5))
        sleep(1)
        keep("\(name)-6-saved")

        app.buttons["Back to Tools"].tap()
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.staticTexts["Connection"].waitForExistence(timeout: 5))
        keep("\(name)-7-settings")
        app.swipeUp()
        keep("\(name)-8-settings-bottom")
        app.swipeDown()
        app.buttons["Pair this iPhone"].tap()
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 5))
        sleep(1)
        keep("\(name)-9-pairing")
        app.buttons["Close"].tap()
        app.swipeUp()
        app.buttons["Credits and licenses"].tap()
        XCTAssertTrue(app.staticTexts["Credits"].waitForExistence(timeout: 5))
        keep("\(name)-10-credits")
    }

    private func allowLocation() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.buttons["Allow While Using App"]
        if allow.waitForExistence(timeout: 8) { allow.tap() }
    }

    private func keep(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
