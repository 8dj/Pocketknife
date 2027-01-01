import ActivityKit
import Foundation

/// The Dynamic Island and the Lock Screen are drawn by a separate part of the app. Some signing apps
/// leave that part out. iOS starts Live Activities without it all the same and shows an empty island,
/// so nothing should start one before checking here.
enum LiveActivities {
    static let isPartInstalled = hasWidgetPart(in: Bundle.main.builtInPlugInsURL)

    /// False as well when the person turned Live Activities off for this app.
    static var canShow: Bool { isPartInstalled && ActivityAuthorizationInfo().areActivitiesEnabled }

    static func hasWidgetPart(in folder: URL?) -> Bool {
        guard let folder,
              let items = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return false }
        return items.contains { item in
            guard item.pathExtension == "appex",
                  let info = NSDictionary(contentsOf: item.appending(path: "Info.plist")),
                  let part = info["NSExtension"] as? [String: Any] else { return false }
            return part["NSExtensionPointIdentifier"] as? String == "com.apple.widgetkit-extension"
        }
    }

    /// Takes down what an earlier run left behind, for example when the app was closed while pairing.
    static func endLeftovers() async {
        for old in Activity<PairingActivityAttributes>.activities {
            await old.end(nil, dismissalPolicy: .immediate)
        }
    }
}
