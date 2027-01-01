import ActivityKit
import SwiftUI
import UserNotifications

/// Starts the made-up activities and moves them along.
///
/// iOS runs every clock and bar in them by itself. Only the words in between have to come from the app, so
/// it stays awake in the background while there are any left.
@MainActor
final class IslandModel: ObservableObject {
    static let shared = IslandModel()

    @Published private(set) var running: Set<IslandKind> = []
    @Published private(set) var problem: String?
    @Published private var all: [String: IslandSettings]
    private var activities: [IslandKind: Activity<IslandAttributes>] = [:]
    private var clocks: [IslandKind: Task<Void, Never>] = [:]
    private var awake: Set<IslandKind> = []
    private let defaults: UserDefaults
    private static let key = "islands"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        all = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([String: IslandSettings].self, from: $0) } ?? [:]
        // They outlive the app, so the ones from before are picked up again.
        for activity in Activity<IslandAttributes>.activities {
            guard let kind = IslandKind(rawValue: activity.attributes.kind), activity.activityState == .active || activity.activityState == .stale else { continue }
            follow(activity, kind)
        }
    }

    subscript(kind: IslandKind) -> IslandSettings {
        get {
            guard var settings = all[kind.rawValue] else { return kind.standard }
            // A day that is over can't be counted down to.
            if kind == .countdown, settings.date <= .now { settings.date = kind.standard.date }
            return settings
        }
        set {
            all[kind.rawValue] = newValue
            defaults.set(try? JSONEncoder().encode(all), forKey: Self.key)
        }
    }

    // MARK: - On and off

    /// `length` is for tests, which can't wait for minutes.
    func start(_ kind: IslandKind, length: TimeInterval? = nil) async {
        problem = nil
        await stop(kind)
        let content = self[kind].content(for: kind, start: .now, length: length, at: .now)
        do {
            let activity = try Activity.request(
                attributes: IslandAttributes(kind: kind.rawValue), content: .init(state: content, staleDate: kind == .text ? nil : content.end)
            )
            follow(activity, kind)
            if kind == .timer { await TimerBell.set(for: content.end, title: content.title) }
        } catch { problem = Self.explain(error) }
    }

    func stop(_ kind: IslandKind) async {
        let activity = activities[kind]
        forget(kind)
        if kind == .timer { TimerBell.cancel() }
        // The clock that calls this at the end was just cancelled, and ending it must still go through.
        await Task { await activity?.end(nil, dismissalPolicy: .immediate) }.value
    }

    private func follow(_ activity: Activity<IslandAttributes>, _ kind: IslandKind) {
        activities[kind] = activity
        running.insert(kind)
        clocks[kind] = Task {
            async let taken: Void = waitUntilTaken(activity, kind)
            await move(activity, kind)
            await taken
        }
    }

    private func forget(_ kind: IslandKind) {
        clocks.removeValue(forKey: kind)?.cancel()
        activities[kind] = nil
        running.remove(kind)
        if awake.remove(kind) != nil { BackgroundAudioManager.shared.requestStop() }
    }

    /// People can swipe it away, and iOS takes it down after some hours.
    private func waitUntilTaken(_ activity: Activity<IslandAttributes>, _ kind: IslandKind) async {
        for await state in activity.activityStateUpdates where state == .ended || state == .dismissed {
            if activities[kind]?.id == activity.id { forget(kind) }
            return
        }
    }

    // MARK: - The steps in between

    private func move(_ activity: Activity<IslandAttributes>, _ kind: IslandKind) async {
        var content = activity.content.state
        let length = content.end.timeIntervalSince(content.start), steps = self[kind]
        // Days and plain texts never change.
        guard content.hasEnd else { return }
        awake.insert(kind)
        BackgroundAudioManager.shared.requestStart()
        if kind == .music {
            // Songs start over.
            while await Self.wait(until: content.end) {
                content.start = .now
                content.end = .now.addingTimeInterval(length)
                await activity.update(.init(state: content, staleDate: content.end))
            }
            return
        }
        for stop in content.stops + [1] {
            let moment = content.start.addingTimeInterval(stop * length)
            guard await Self.wait(until: moment) else { return }
            // Some of these are over already when the app was closed in the meantime. Then only the one for now counts.
            let status = steps.content(for: kind, start: content.start, length: length, at: max(moment, .now)).status
            guard status != content.status else { continue }
            content.status = status
            await activity.update(.init(state: content, staleDate: content.end))
        }
        // The last words stay a little, then it clears the island by itself.
        guard await Self.wait(until: content.end.addingTimeInterval(180)) else { return }
        await stop(kind)
    }

    /// False when it was turned off in the meantime.
    private static func wait(until moment: Date) async -> Bool {
        do {
            try await Task.sleep(for: .seconds(max(0, moment.timeIntervalSinceNow)))
            return true
        } catch { return false }
    }

    static func explain(_ error: Error) -> String {
        switch error as? ActivityAuthorizationError {
        case .denied: return "Live Activities are off for Pocketknife. Turn them on in Settings."
        case .targetMaximumExceeded, .globalMaximumExceeded: return "iOS doesn’t allow more of these at once. Turn another one off first."
        case .attributesTooLarge: return "That is too much for the island. Use shorter texts or another picture."
        case .visibility: return "iOS only starts these while Pocketknife is open."
        default: return "iOS didn’t start it. \(error.localizedDescription)"
        }
    }
}

/// The island can't ring, a notification can.
private enum TimerBell {
    private static let id = "island-timer"

    static func set(for date: Date, title: String) async {
        let center = UNUserNotificationCenter.current()
        guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true, date > .now else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = "Time’s up"
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: date.timeIntervalSinceNow, repeats: false)))
    }

    static func cancel() { UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id]) }
}
