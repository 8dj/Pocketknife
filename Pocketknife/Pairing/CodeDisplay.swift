import ActivityKit
import UserNotifications

/// Puts the pairing code where it can be seen from inside Settings: the Dynamic Island or the
/// Lock Screen when the app has the part that draws them, and an ordinary notification otherwise.
@MainActor
final class CodeDisplay {
    private var activity: Activity<PairingActivityAttributes>?
    private let notificationID = "pairing-code"

    /// Returns false when the code can only be seen in the app. iOS only lets an activity start
    /// while the app is open, so this runs before Settings opens.
    func prepare() async -> Bool {
        await LiveActivities.endLeftovers()
        if LiveActivities.canShow {
            activity = try? Activity.request(
                attributes: PairingActivityAttributes(),
                content: .init(state: .init(code: nil), staleDate: nil)
            )
        }
        if activity != nil { return true }
        return (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    func show(_ code: String) {
        let spaced = PairingCode.spaced(code)
        if let activity {
            let alert = AlertConfiguration(title: "Your code is \(spaced)", body: "Type it in Settings.", sound: .default)
            Task { await activity.update(.init(state: .init(code: code), staleDate: nil), alertConfiguration: alert) }
            return
        }
        let content = UNMutableNotificationContent()
        content.title = "Your code is \(spaced)"
        content.body = "Type it in Settings."
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: notificationID, content: content, trigger: nil))
    }

    func finish() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [notificationID])
        center.removeDeliveredNotifications(withIdentifiers: [notificationID])
        guard let activity else { return }
        self.activity = nil
        Task { await activity.end(nil, dismissalPolicy: .immediate) }
    }
}
