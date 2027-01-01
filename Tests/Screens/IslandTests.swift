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
