import XCTest

/// Looks at the pairing code from outside the app, the way a person does while typing it in Settings.
/// One of these needs the part that draws the Dynamic Island. The other runs after the build removed it,
/// because some signing apps do the same.
final class IslandTests: XCTestCase {
    private let app = XCUIApplication()
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUp() {
        continueAfterFailure = true
    }

    override func record(_ issue: XCTIssue) {
        print("SPRINGBOARD AT FAILURE\n\(springboard.debugDescription)\nEND OF SPRINGBOARD")
        super.record(issue)
    }

    func testTheIslandShowsTheCode() {
        startPairingAndLeave()
        look("just after leaving")
        // The code comes eight seconds after pairing starts.
        XCTAssertTrue(code.waitForExistence(timeout: 25), "The code never showed in the Dynamic Island")
        look("with the code")
        sleep(8)
        let resting = look("at rest")
        XCTAssertGreaterThan(resting.litPixels, 10, "The Dynamic Island is empty")
        holdTheIsland()
        XCTAssertGreaterThan(look("held").litPixels, 10, "The open Dynamic Island is empty")
    }

    func testADeliveryShowsInTheIsland() {
        app.launchArguments = ["-setupFinished", "YES", "-locationMapShown", "NO"]
        app.launch()
        answer("Allow While Using App", timeout: 8)
        XCTAssertTrue(app.staticTexts["Tools"].waitForExistence(timeout: 15))
        let tile = app.buttons["Dynamic Island"]
        for _ in 0..<8 where !(tile.exists && tile.isHittable) { app.swipeUp() }
        tile.tap()
        app.buttons["Edit Delivery"].tap()
        let name = app.textFields["Restaurant or app"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        name.typeText(" Nine\n")
        app.buttons["Show it"].tap()
        XCTAssertTrue(app.switches["Delivery"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.switches["Delivery"].value as? String, "1", "The switch doesn’t say that it runs")
        XCUIDevice.shared.press(.home)
        let closed = lookUntilItIsDrawn("delivery, closed")
        XCTAssertGreaterThan(closed.litPixels, 10, "The Dynamic Island is empty")
        XCTAssertTrue(closed.isOpen, "Nothing next to the camera")
        XCTAssertTrue(onSpringboard("min"), "It doesn’t say how long it takes")
        holdTheIsland()
        XCTAssertGreaterThan(look("delivery, open").litPixels, 100)
        for text in ["Burger Place Nine", "Preparing your order", "2 items"] { XCTAssertTrue(onSpringboard(text), "No “\(text)” in the open island") }
        print("SPRINGBOARD with the delivery\n\(springboard.debugDescription)\nEND OF SPRINGBOARD")
        app.activate()
        app.switches["Delivery"].tap()
        XCUIDevice.shared.press(.home)
        sleep(3)
        XCTAssertFalse(look("after turning it off").isOpen, "It is still there")
    }

    func testPerformanceShowsOverOtherApps() {
        app.launchArguments = ["-setupFinished", "YES", "-simulatedPhone", "YES", "-locationMapShown", "NO"]
        app.launch()
        answer("Allow While Using App", timeout: 8)
        XCTAssertTrue(app.buttons["Performance"].waitForExistence(timeout: 15))
        app.buttons["Performance"].tap()
        let toggle = app.switches["Show over other apps, In the Dynamic Island"].exists ? app.switches["Show over other apps, In the Dynamic Island"] : app.switches.firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        toggle.switches.firstMatch.exists ? toggle.switches.firstMatch.tap() : toggle.tap()
        XCUIDevice.shared.press(.home)
        sleep(6)
        XCTAssertGreaterThan(look("performance").litPixels, 10, "The Dynamic Island is empty")
        XCTAssertTrue(onSpringboard("fps"), "No frames in the island")
        XCTAssertTrue(onSpringboard("%"), "No processor in the island")
        app.activate()
        toggle.switches.firstMatch.exists ? toggle.switches.firstMatch.tap() : toggle.tap()
        XCUIDevice.shared.press(.home)
        sleep(4)
        XCTAssertFalse(look("performance, off").isOpen, "It is still there")
    }

    func testThereIsNoEmptyIslandWithoutItsPart() {
        startPairingAndLeave()
        XCTAssertFalse(look("just after leaving").isOpen, "An empty Dynamic Island")
        XCTAssertTrue(code.waitForExistence(timeout: 25), "The code never showed outside the app")
        look("with the code")
        sleep(8)
        XCTAssertFalse(look("at rest").isOpen, "An empty Dynamic Island")
        swipeOverTheIsland()
        XCTAssertFalse(look("after a swipe").isOpen, "Swiping stretched an empty Dynamic Island")
        holdTheIsland()
        XCTAssertFalse(look("held").isOpen, "Holding opened an empty Dynamic Island")
    }

    // MARK: - Steps

    private func startPairingAndLeave() {
        app.launchArguments = ["-setupFinished", "YES", "-simulatedPairing", "YES"]
        app.launch()
        answer("Allow While Using App", timeout: 8)
        app.tabBars.buttons["Settings"].tap()
        let pair = app.buttons["Pair this iPhone"]
        XCTAssertTrue(pair.waitForExistence(timeout: 15))
        pair.tap()
        XCTAssertTrue(app.staticTexts["Your code"].waitForExistence(timeout: 15))
        // Only asked when the code has to come as a notification.
        answer("Allow", timeout: 4)
        XCUIDevice.shared.press(.home)
        sleep(1)
    }

    private func answer(_ button: String, timeout: TimeInterval) {
        let button = springboard.buttons[button]
        if button.waitForExistence(timeout: timeout) { button.tap() }
    }

    /// Spelled out for VoiceOver in the island, and written as two groups everywhere else.
    private var code: XCUIElement {
        springboard.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@", "482 915", "4 8 2 9 1 5"))
            .firstMatch
    }

    private func onSpringboard(_ text: String) -> Bool {
        springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch.waitForExistence(timeout: 5)
    }

    private func point(x: CGFloat) -> XCUICoordinate {
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: x, dy: 30))
    }

    private func swipeOverTheIsland() {
        point(x: -50).press(forDuration: 0.05, thenDragTo: point(x: 50))
        usleep(400_000)
    }

    private func holdTheIsland() {
        point(x: 0).press(forDuration: 1.2)
        usleep(600_000)
    }

    // MARK: - Measuring

    private struct Island: CustomStringConvertible {
        /// In points. Empty when nothing black is around the camera.
        var frame = CGRect.zero
        /// Points inside it that aren't black.
        var litPixels = 0
        /// The bare camera cutout is 126 by 37.
        var isOpen: Bool { frame.width > 140 || frame.height > 45 }
        var description: String { "\(Int(frame.width)) by \(Int(frame.height)) at \(Int(frame.minY)), \(litPixels) lit" }
    }

    @discardableResult
    private func look(_ moment: String) -> Island {
        let island = measure()
        print("ISLAND \(moment): \(island)")
        return island
    }

    /// iOS starts the part that draws it only now, and a slow simulator takes its time.
    private func lookUntilItIsDrawn(_ moment: String) -> Island {
        let start = Date()
        sleep(3)
        for _ in 0..<12 where measure().litPixels <= 10 { sleep(2) }
        print("ISLAND \(moment) after \(Int(Date().timeIntervalSince(start))) seconds")
        return look(moment)
    }

    /// Follows the black around the camera outwards, then counts what is drawn inside that shape.
    private func measure() -> Island {
        let screenshot = XCUIScreen.main.screenshot().image
        guard let picture = screenshot.cgImage else { return Island() }
        // One pixel per point is enough, and much less to go through.
        let width = Int(screenshot.size.width), height = Int(screenshot.size.height), rows = 260
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        CGContext(
            data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )?.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
        func isBlack(_ x: Int, _ y: Int) -> Bool {
            let start = (y * width + x) * 4
            return pixels[start] < 8 && pixels[start + 1] < 8 && pixels[start + 2] < 8
        }

        let seed = (x: width / 2, y: 30)
        guard isBlack(seed.x, seed.y) else { return Island() }
        var seen = [Bool](repeating: false, count: width * rows)
        var queue = [seed]
        seen[seed.y * width + seed.x] = true
        var left = seed.x, right = seed.x, top = seed.y, bottom = seed.y
        while let (x, y) = queue.popLast() {
            left = min(left, x); right = max(right, x); top = min(top, y); bottom = max(bottom, y)
            for (nextX, nextY) in [(x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)]
            where nextX >= 0 && nextX < width && nextY >= 0 && nextY < rows && !seen[nextY * width + nextX] && isBlack(nextX, nextY) {
                seen[nextY * width + nextX] = true
                queue.append((nextX, nextY))
            }
        }
        let box = CGRect(x: left, y: top, width: right - left + 1, height: bottom - top + 1)
        // The corners are round, and a little of what is behind them doesn't count.
        let shape = UIBezierPath(roundedRect: box.insetBy(dx: 3, dy: 3), cornerRadius: min(box.height / 2, 44) - 3)
        var lit = 0
        for y in top...bottom {
            for x in left...right where !isBlack(x, y) && shape.contains(CGPoint(x: x, y: y)) { lit += 1 }
        }
        return Island(frame: box, litPixels: lit)
    }
}
