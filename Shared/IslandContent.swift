import ActivityKit
import Foundation

/// Everything from the Dynamic Island tool, whatever it pretends to be.
struct IslandAttributes: ActivityAttributes {
    typealias ContentState = IslandContent

    /// Which one it is, so the app finds it again after a restart.
    let kind: String
}

/// What is in the island. iOS allows 4 KB for all of it, the picture included.
struct IslandContent: Codable, Hashable {
    enum Layout: String, Codable { case journey, player, timer, days, text, readings }

    var layout: Layout
    var title = ""
    var status = ""
    /// What it says once the time is up. iOS can switch to this one without the app.
    var lastStatus = ""
    var detail = ""
    var symbol = "sparkles"
    /// Red, green and blue, like 0xB9ADFE.
    var color: UInt32 = 0xB9ADFE
    var picture: Data?
    var start = Date.now
    var end = Date.now
    /// Where one part of the way ends and the next begins, from 0 to 1.
    var stops: [Double] = []

    var hasEnd: Bool { layout == .journey || layout == .timer || layout == .player }

    /// The times each part of the bar fills up.
    var parts: [ClosedRange<Date>] {
        let length = max(1, end.timeIntervalSince(start)), edges = [0] + stops + [1]
        return zip(edges, edges.dropFirst()).map { start.addingTimeInterval($0 * length)...start.addingTimeInterval(max($0, $1) * length) }
    }
}
