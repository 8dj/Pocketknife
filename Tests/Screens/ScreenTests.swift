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
            // It is still saved from the time before when this runs in dark mode.
            let saveRoute = app.buttons["Save this route"]
            if saveRoute.exists { saveRoute.tap() }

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
            // The build sets up a stand-in for LocalDevVPN before these tests.
            XCTAssertTrue(app.buttons["LocalDevVPN, On"].waitForExistence(timeout: 5), "The VPN isn’t noticed")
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

    /// Everything that only a real iPhone has is made up here, so this is about the page.
    func testTestingAllTools() {
        launch(arguments: ["-simulatedPhone", "YES", "-setupFinished", "YES"])
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.buttons["Test all tools"].waitForExistence(timeout: 10))
        app.buttons["Test all tools"].tap()
        XCTAssertTrue(app.buttons["Start"].waitForExistence(timeout: 5))
        app.buttons["Start"].tap()
        XCTAssertTrue(app.buttons["Copy report"].waitForExistence(timeout: 120), "It never ends")
        keep("light-all-tools-tested")
        XCTAssertTrue(app.staticTexts["Nothing is broken"].exists)
        app.buttons["Copy report"].tap()
        XCTAssertTrue(app.buttons["Copied"].waitForExistence(timeout: 5))
    }

    // MARK: - Things that were broken once

    func testTheMapOnToolsOpensLocation() {
        launch()
        let map = app.buttons["Open Location"]
        XCTAssertTrue(map.waitForExistence(timeout: 20))
        map.tap()
        XCTAssertTrue(app.buttons["Back to Tools"].waitForExistence(timeout: 10), "Tapping the map did nothing")
    }

    func testSwipingFromTheEdgeGoesBack() {
        launch()
        openLocation()
        XCTAssertTrue(app.buttons["Back to Tools"].waitForExistence(timeout: 10))
        sleep(2)
        point(x: 0, y: 0.5).press(forDuration: 0.05, thenDragTo: point(x: 0.9, y: 0.5))
        XCTAssertTrue(app.buttons["Hide map"].waitForExistence(timeout: 10), "The swipe did nothing")
    }

    func testTappingAPanelDoesNotReachTheMapBehindIt() {
        launch()
        openLocation()
        let title = app.staticTexts["Where to?"]
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        sleep(2)
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: app.frame.width * 0.8, dy: title.frame.midY)).tap()
        XCTAssertFalse(app.buttons["Set location"].waitForExistence(timeout: 4), "The tap dropped a pin under the panel")
    }

    func testTappingTheMapClosesTheSearch() {
        launch()
        openLocation()
        let field = app.textFields["Search a place"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        XCTAssertTrue(app.buttons["Clear search"].waitForExistence(timeout: 5))
        tapMap(x: 0.5, y: 0.4)
        sleep(2)
        XCTAssertFalse(app.buttons["Clear search"].exists, "The search stayed open")
        XCTAssertFalse(app.buttons["Set location"].exists, "Closing the search dropped a pin")
    }

    func testTheMapStaysWhereItWasLeft() {
        launch()
        openLocation()
        XCTAssertTrue(app.staticTexts["Where to?"].waitForExistence(timeout: 10))
        sleep(4)
        tapMap(x: 0.5, y: 0.42)
        XCTAssertTrue(app.buttons["Set location"].waitForExistence(timeout: 10))
        point(x: 0.5, y: 0.42).press(forDuration: 0.1, thenDragTo: point(x: 0.3, y: 0.32))
        sleep(3)
        guard let before = pinFrame() else { return XCTFail("No pin") }
        app.buttons["Back to Tools"].tap()
        XCTAssertTrue(app.buttons["Hide map"].waitForExistence(timeout: 10))
        openLocation()
        sleep(5)
        guard let after = pinFrame() else { return XCTFail("The pin is out of view") }
        XCTAssertEqual(before.midX, after.midX, accuracy: 25)
        XCTAssertEqual(before.midY, after.midY, accuracy: 25)
    }

    func testARouteComesIntoViewAndStaysSaved() {
        continueAfterFailure = true
        launch()
        openLocation()
        XCTAssertTrue(app.staticTexts["Where to?"].waitForExistence(timeout: 10))
        sleep(4)
        app.buttons["Route"].firstMatch.tap()
        sleep(1)
        tapMap(x: 0.7, y: 0.35)
        if app.staticTexts["Start where?"].waitForExistence(timeout: 3) { tapMap(x: 0.3, y: 0.45) }
        XCTAssertTrue(app.buttons["Start moving"].waitForExistence(timeout: 30))
        // The end stays where it was tapped until the map moves to show the whole route.
        let end = app.otherElements["End"].firstMatch
        var moved = false
        for _ in 0..<8 where !moved {
            sleep(1)
            moved = abs(end.frame.midX - app.frame.width * 0.7) > 15 || abs(end.frame.midY - app.frame.height * 0.35) > 15
        }
        XCTAssertTrue(moved, "The map didn’t move to the route")

        let saveRoute = app.buttons["Save this route"]
        if saveRoute.exists { saveRoute.tap() }
        app.buttons["Saved"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Places"].waitForExistence(timeout: 5) || app.staticTexts["Routes"].exists)
        app.buttons["Route"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Start moving"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Save this route"].exists, "The route can be saved twice")
    }

    func testSetupComesBeforeTheLocationQuestion() {
        // An app that is still open asks again as soon as its permission is reset.
        app.terminate()
        app.resetAuthorizationStatus(for: .location)
        launch(arguments: ["-setupFinished", "NO"])
        XCTAssertTrue(app.staticTexts["Set up Pocketknife"].waitForExistence(timeout: 20))
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        XCTAssertFalse(springboard.buttons["Allow While Using App"].waitForExistence(timeout: 6), "The question covers the setup")
    }

    // MARK: - Helpers

    private func point(x: CGFloat, y: CGFloat) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
    }

    /// The pin is the only thing on the map with this size.
    private func pinFrame() -> CGRect? {
        app.otherElements["AnnotationContainer"].children(matching: .other).allElementsBoundByIndex
            .map(\.frame).first { abs($0.width - 44) < 1 && abs($0.height - 62) < 1 && app.frame.intersects($0) }
    }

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
