import Foundation

/// Everything the app remembers about the person's choices, in one place.
enum Preferences {
    enum Key {
        static let setupFinished = "setupFinished"
        static let keepRunning = "keepRunningWhenLocked"
        static let mapShown = "locationMapShown"
        static let developerModeConfirmed = "developerModeConfirmed"
    }

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            Key.keepRunning: true,
            Key.mapShown: true
        ])
    }

    static var keepRunning: Bool { UserDefaults.standard.bool(forKey: Key.keepRunning) }

    static var isMapShown: Bool {
        get { UserDefaults.standard.bool(forKey: Key.mapShown) }
        set { UserDefaults.standard.set(newValue, forKey: Key.mapShown) }
    }
}
