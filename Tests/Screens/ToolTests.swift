import Network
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
            XCTAssertTrue(wait(for: "One setting first"))
            XCTAssertTrue(has("http://127.0.0.1:8199"))
        }
        open("App traffic", arguments: ["-trafficIsSetUp", "YES"]) {
            app.buttons["Start"].tap()
            XCTAssertTrue(wait(for: "Open another app"))
            // What an app says when it connects.
            let links = [("example.com", "Kite/12 CFNetwork/3826 Darwin/27.0.0"), ("app-measurement.com", "Kite/12 CFNetwork/3826 Darwin/27.0.0"), ("www.apple.com", "cloudd/1 CFNetwork/3826")].map { host, agent in
                let link = NWConnection(host: "127.0.0.1", port: 8199, using: .tcp)
                link.start(queue: .global())
                link.send(content: Data("CONNECT \(host):443 HTTP/1.1\r\nHost: \(host):443\r\nUser-Agent: \(agent)\r\n\r\n".utf8), completion: .idempotent)
                return link
            }
            defer { links.forEach { $0.cancel() } }
            let kite = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Kite' AND label CONTAINS '2 places, 1 ad tracker'")).firstMatch
            XCTAssertTrue(kite.waitForExistence(timeout: 15))
            XCTAssertTrue(has("iCloud"), "cloudd goes by iCloud")
            kite.tap()
            XCTAssertTrue(wait(for: "example.com"))
            XCTAssertTrue(has("Block ad trackers"))
            app.buttons["Timeline"].tap()
            XCTAssertTrue(wait(for: "app-measurement.com"))
            app.buttons["Stop"].tap()
            XCTAssertTrue(wait(for: "Stopped"))
            app.buttons["Save the list"].tap()
            XCTAssertTrue(app.otherElements["ActivityListView"].waitForExistence(timeout: 15) || app.navigationBars["UIActivityContentView"].exists, "No share sheet")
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
            // It only says so for four seconds, and the question about Photos may come first or not at all.
            let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
            var isSaved = false
            for _ in 0..<40 where !isSaved {
                if allow.exists { allow.tap() }
                isSaved = app.buttons["Saved to Photos"].waitForExistence(timeout: 1)
            }
            XCTAssertTrue(isSaved)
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
        // The system says this, above Safari. It would also cover every test that comes after this one.
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        XCTAssertTrue(springboard.staticTexts["Profile Downloaded"].waitForExistence(timeout: 20), "iOS didn’t take the profile: \(springboard.debugDescription)")
        springboard.buttons["Close"].tapIfThere()
    }

    func testCleaners() {
        open("Metadata") { XCTAssertTrue(has("Choose a file")) }
        open("Photo cleaner") {
            app.buttons["Choose photos"].tap()
            // The simulator comes with a few sample photos.
            pickAPhoto()
            XCTAssertTrue(wait(for: "Hidden in this photo") || has("Nothing is hidden"), "The photo didn’t open")
            guard app.buttons["Make a clean copy"].exists else { return }
            keep("Photo cleaner, found")
            app.buttons["Make a clean copy"].tap()
            XCTAssertTrue(wait(for: "Nothing hidden left"), "The photo couldn’t be cleaned")
        }
    }

    func testMediaSaver() {
        start()
        openTile("Media saver")
        let field = app.textFields["Paste a link"]
        func save(_ link: String) {
            XCTAssertTrue(field.waitForExistence(timeout: 10))
            field.tap()
            if app.buttons["Clear the link"].exists { app.buttons["Clear the link"].tap() }
            field.typeText(link + "\n")
        }
        save("hello")
        XCTAssertTrue(wait(for: "There is no link in that"))
        save("https://youtu.be/jNQXAC9IVRw")
        XCTAssertTrue(wait(for: "A day at the zoo"))
        XCTAssertTrue(app.buttons["1080p"].isSelected)
        keep("Media saver")
        app.buttons["Audio only"].tap()
        app.buttons["Save (2 MB)"].tap()
        XCTAssertTrue(wait(for: "Photos can’t keep sound"))
        save("https://example.com/hill")
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        for _ in 0..<20 where !has("Saved to Photos") { allow.tapIfThere() }
        XCTAssertTrue(has("A picture of a hill"), "It isn’t in the list")
        save("https://www.instagram.com/p/BA/")
        XCTAssertTrue(app.buttons["Log in to Instagram"].waitForExistence(timeout: 10))
        app.swipeUp()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Stories'")).firstMatch.tap()
        XCTAssertTrue(app.buttons["Story by the.trail"].waitForExistence(timeout: 10))
        XCTAssertTrue(wait(for: "Not seen"))
        keep("Stories")
        XCTAssertLessThan(app.buttons["Save this story"].frame.maxY, app.tabBars.firstMatch.frame.minY, "The button is behind the tab bar")
        app.buttons["Save this story"].tap()
        // Stories move on quickly, and the list stays.
        sleep(4)
        app.buttons["Back to Media saver"].tap()
        XCTAssertTrue(wait(for: "Story by @"), "The story wasn’t saved")
    }

    func testCards() {
        start()
        openTile("Cards")
        XCTAssertTrue(wait(for: "Drop your picture"))
        app.buttons["Drop your picture"].tap()
        pickAPhoto()
        XCTAssertTrue(app.buttons["Card"].waitForExistence(timeout: 15))
        keep("Cards")
        // Without a certificate the button explains what it needs.
        app.buttons["Add to Apple Wallet"].tap()
        XCTAssertTrue(wait(for: "One certificate first"))
        keep("Apple Wallet")
        app.buttons["Save request"].tap()
        XCTAssertTrue(app.otherElements["ActivityListView"].waitForExistence(timeout: 20) || app.navigationBars["UIActivityContentView"].exists, "No share sheet")
        // The way a shortcut opens it, from anywhere.
        XCUIDevice.shared.press(.home)
        XCUIDevice.shared.system.open(URL(string: "pocketknife://card")!)
        let card = app.images["Your card"]
        if !card.waitForExistence(timeout: 15) { XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Open"].tapIfThere() }
        XCTAssertTrue(card.waitForExistence(timeout: 10), "The link doesn’t show the card")
        keep("Cards, full size")
        card.tap()
        XCTAssertTrue(app.buttons["Card"].waitForExistence(timeout: 10), "It doesn’t close")
    }

    func testPermissions() {
        open("Permissions") {
            XCTAssertTrue(wait(for: "6 apps"), "Safari doesn’t ask for anything")
            XCTAssertTrue(app.buttons["Choose the file"].exists)
            app.buttons["Camera"].tap()
            XCTAssertTrue(wait(for: "May ask for camera"))
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Kite'")).firstMatch.tap()
            XCTAssertTrue(wait(for: "“To take pictures”"))
            XCTAssertTrue(has("Ad networks built in"))
        }
    }

    func testHomeScreenBackup() {
        open("Home Screen", title: "Home Screen backup") {
            XCTAssertTrue(wait(for: "2 pages"))
            app.buttons["Back it up"].tap()
            let name = app.alerts.textFields.firstMatch
            XCTAssertTrue(name.waitForExistence(timeout: 10))
            name.typeText(" and more")
            app.alerts.buttons["Save"].tap()
            XCTAssertTrue(wait(for: "and more"))
            tapOnTop("Restore")
            XCTAssertTrue(wait(for: "Put everything back like"))
            tapOnTop("Restore", besides: 1)
            XCTAssertTrue(wait(for: "Everything is back like"))
            XCTAssertTrue(has("Before “"), "The layout from before wasn’t saved")
        }
    }

    /// With a certificate that only the Simulator takes.
    func testAddingACardToWallet() {
        start(["-simulatedWallet", "YES"])
        openTile("Cards")
        XCTAssertTrue(wait(for: "Drop your picture"))
        app.buttons["Drop your picture"].tap()
        pickAPhoto()
        XCTAssertTrue(app.buttons["Card"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["Apple Wallet certificate"].exists)
        app.buttons["Add to Apple Wallet"].tap()
        sleep(8)
        keep("Wallet sheet")
        let add = app.buttons.matching(NSPredicate(format: "label IN {'Add', 'Hinzufügen'}")).firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 20), "Wallet didn’t ask")
        add.tap()
        XCTAssertTrue(app.buttons["Show in Wallet"].waitForExistence(timeout: 20), "It isn’t in Wallet")
        keep("Card in Wallet")
        app.buttons["Show in Wallet"].tap()
        let wallet = XCUIApplication(bundleIdentifier: "com.apple.Passbook")
        XCTAssertTrue(wallet.wait(for: .runningForeground, timeout: 20), "Wallet doesn’t open")
        sleep(4)
        print("SCREEN light-Wallet itself\n\(wallet.debugDescription)\nEND OF SCREEN")
    }

    func testVault() {
        start()
        openTile("Vault")
        let password = "open sesame"
        // The build may try this a second time, and then there is a vault already.
        if !wait(for: "Locked") {
            app.secureTextFields["New password"].tap()
            app.secureTextFields["New password"].typeText(password)
            XCTAssertFalse(app.buttons["Create the vault"].isEnabled)
            app.secureTextFields["The same one again"].tap()
            app.secureTextFields["The same one again"].typeText(password + "\n")
            app.buttons["Create the vault"].tap()
            XCTAssertTrue(wait(for: "Nothing in here yet"))
            keep("Vault, empty")
            addAPhotoToTheVault()
            app.buttons["Lock"].tap()
            XCTAssertTrue(wait(for: "Locked"))
        }
        let usePassword = app.buttons["Use the password"]
        if usePassword.waitForExistence(timeout: 3) { usePassword.tap() }
        app.secureTextFields["Password"].tap()
        app.secureTextFields["Password"].typeText("wrong\n")
        XCTAssertTrue(wait(for: "That isn’t the password"))
        keep("Vault, locked")
        app.secureTextFields["Password"].tap()
        app.secureTextFields["Password"].typeText(XCUIKeyboardKey.delete.rawValue)
        app.secureTextFields["Password"].typeText(password + "\n")
        XCTAssertTrue(wait(for: "1 item"), "The photo isn’t in the vault any more")
        // Leaving the app locks it.
        XCUIDevice.shared.press(.home)
        sleep(2)
        app.activate()
        XCTAssertTrue(wait(for: "Locked"))
        XCTAssertFalse(has("1 item"))
    }

    private func addAPhotoToTheVault() {
        app.buttons["Add photos or files"].tap()
        app.buttons["Photos and videos"].tap()
        pickAPhoto()
        XCTAssertTrue(wait(for: "Delete the original from Photos?"), "Nobody asked about the original")
        app.buttons["Keep them"].tap()
        XCTAssertTrue(wait(for: "1 item"))
        let tile = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'IMG_'")).firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 5), "No tile for the photo")
        keep("Vault")
        tile.tap()
        let close = app.buttons.matching(NSPredicate(format: "identifier == 'QLOverlayDoneButtonAccessibilityIdentifier' OR label == 'Done'")).firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 15), "It didn’t open")
        keep("Vault, looking at a photo")
        // iOS hides its buttons after a moment, and a tap on the photo brings them back.
        for _ in 0..<5 where !close.exists {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            _ = close.waitForExistence(timeout: 2)
        }
        close.tap()
        XCTAssertTrue(wait(for: "1 item"))
    }

    func testPhoneCheckup() {
        start()
        openTile("Checkup")
        app.buttons["Start"].tap()
        XCTAssertTrue(wait(for: "Five plain colors"))
        tapOnTop("Start")
        for color in ["White", "Red", "Green", "Blue", "Black"] {
            let fill = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", color)).firstMatch
            XCTAssertTrue(fill.waitForExistence(timeout: 5), "No \(color)")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        app.buttons["Yes, all even"].tap()
        XCTAssertTrue(wait(for: "1 good so far"))
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Touch'")).firstMatch.tap()
        XCTAssertTrue(wait(for: "72 left"))
        for row in 0..<12 {
            let y = (Double(row) + 0.5) / 12
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: y)).press(forDuration: 0.01, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: y)))
        }
        XCTAssertTrue(wait(for: "2 good so far"), "Rubbing over every square wasn’t enough")
        app.buttons["Continue"].tap()
        app.buttons["Yes, clearly"].tap()
        app.buttons["No, or only faintly"].tap()
        XCTAssertTrue(wait(for: "2 good, 1 problem"))
        XCTAssertTrue(has("The ear speaker is quiet or silent. 9 tests left."))
        keep("Phone checkup")
        // None of these sensors is in a simulator. Their pages still have to open, and close without a result.
        for test in ["Cameras", "Flash", "Vibration", "Motion", "Compass", "Buttons", "GPS"] {
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", test)).firstMatch.tap()
            XCTAssertTrue(app.buttons["Stop the test"].waitForExistence(timeout: 10), test)
            XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"].tapIfThere()
            keep(test)
            app.buttons["Stop the test"].tap()
        }
        XCTAssertTrue(wait(for: "2 good, 1 problem"))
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

    private func start(_ arguments: [String] = []) {
        app.launchArguments = ["-setupFinished", "YES", "-simulatedPhone", "YES", "-locationMapShown", "NO"] + arguments
        app.launch()
        answerLocation()
    }

    private func keep(_ name: String) {
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
        print("SCREEN light-\(name)\n\(app.debugDescription)\nEND OF SCREEN")
    }

    /// Uses the page in light mode, and only looks at it in dark mode.
    private func open(_ tile: String, title: String? = nil, arguments: [String] = [], _ use: () -> Void) {
        for (appearance, look) in [(XCUIDevice.Appearance.light, "light"), (.dark, "dark")] {
            XCUIDevice.shared.appearance = appearance
            start(arguments)
            openTile(tile)
            XCTAssertTrue(app.staticTexts[title ?? tile].waitForExistence(timeout: 10))
            if look == "light" { use() } else { sleep(2) }
            let picture = XCTAttachment(screenshot: app.screenshot())
            picture.name = "\(look)-\(tile)"
            picture.lifetime = .keepAlways
            add(picture)
            print("SCREEN \(look)-\(tile)\n\(app.debugDescription)\nEND OF SCREEN")
            app.terminate()
        }
    }

    private func openTile(_ tile: String) {
        XCTAssertTrue(app.staticTexts["Tools"].waitForExistence(timeout: 20))
        let button = app.buttons[tile]
        _ = button.waitForExistence(timeout: 3)
        // Tiles further down only exist once they are on screen.
        for _ in 0..<8 where !(button.exists && button.isHittable) { app.swipeUp() }
        XCTAssertTrue(button.exists, "No tile for \(tile)")
        button.tap()
    }

    /// In iOS's own photo picker, where the first picture is the icon of a hint.
    private func pickAPhoto() {
        let photo = app.images["PXGGridLayout-Info"].firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 25), "No photos to pick")
        // The pictures belong to another app, so what iOS says about whether they can be tapped isn't true.
        photo.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        for name in ["Done", "Add"] where app.buttons[name].waitForExistence(timeout: 3) && app.buttons[name].isEnabled {
            app.buttons[name].tap()
            return
        }
    }

    /// For a button whose name is also on the page behind this one. `besides` is how many of those there are.
    private func tapOnTop(_ name: String, besides others: Int = 0) {
        var button: XCUIElement?
        // Keyboards and dialogs need a moment to get out of the way.
        for _ in 0..<20 where button == nil {
            let all = app.buttons.matching(identifier: name).allElementsBoundByIndex
            if all.count > others { button = all.last { $0.isHittable } }
            if button == nil { usleep(400_000) }
        }
        XCTAssertNotNil(button, "\(name) can’t be tapped")
        button?.tap()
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

private extension XCUIElement {
    func tapIfThere() { if waitForExistence(timeout: 2) { tap() } }
}
