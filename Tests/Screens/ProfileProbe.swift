import XCTest

final class ProfileProbe: XCTestCase {
    func testProfiles() {
        continueAfterFailure = true
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari"), springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        func texts(_ app: XCUIApplication) -> [String] { app.alerts.firstMatch.exists ? app.alerts.firstMatch.staticTexts.allElementsBoundByIndex.map(\.label) + app.alerts.firstMatch.buttons.allElementsBoundByIndex.map { "[\($0.label)]" } : [] }
        for name in ["webclip", "dns"] {
            XCUIDevice.shared.system.open(URL(string: "http://127.0.0.1:8765/\(name).mobileconfig")!)
            let allow = safari.buttons["Allow"]
            let asks = allow.waitForExistence(timeout: 30)
            print("PROFILE \(name) asks: \(asks), safari \(texts(safari)), springboard \(texts(springboard))")
            if asks { allow.tap() }
            for second in 1...6 {
                sleep(1)
                print("PROFILE \(name) +\(second) s: safari \(texts(safari)), springboard \(texts(springboard))")
            }
            print("SCREEN AT FAILURE in Safari \(name)\n\(safari.debugDescription)\nEND OF SCREEN")
        }
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        settings.launch()
        sleep(3)
        print("PROFILE settings: \(settings.cells.allElementsBoundByIndex.prefix(14).map(\.label)) \(settings.buttons.allElementsBoundByIndex.prefix(20).map(\.label))")
        print("PROFILE downloaded row: \(settings.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Profile'")).allElementsBoundByIndex.map(\.label))")
        print("SCREEN AT FAILURE in Settings\n\(settings.debugDescription)\nEND OF SCREEN")
    }
}
