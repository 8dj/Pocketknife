import Foundation

/// Who talked to whom while Pocketknife was listening.
struct TrafficLog: Equatable {
    /// One connection.
    struct Visit: Identifiable, Equatable {
        let id: Int
        let start: Date
        var end: Date?
        /// As the app calls itself, see `AgentName`. Empty when it didn't say.
        let app: String
        let host: String
        let port: UInt16
        let isEncrypted: Bool
        var sent: UInt64 = 0
        var received: UInt64 = 0
        var bytes: UInt64 { sent + received }
    }

    struct Place: Equatable {
        let host: String
        var bytes: UInt64 = 0
        var visits = 0
    }

    struct User: Identifiable, Equatable {
        /// The app's name, as in `Visit`.
        let id: String
        var bytes: UInt64 = 0
        var places: [Place] = []
    }

    /// More would only fill the memory. The totals go on.
    static let limit = 5_000

    /// Oldest first.
    private(set) var visits: [Visit] = []
    private(set) var users: [String: User] = [:]
    private(set) var bytes: UInt64 = 0
    private(set) var count = 0
    /// Where a visit is in `visits`, which loses its oldest ones.
    private var dropped = 0

    /// Busiest first.
    var ranking: [User] { users.values.sorted { ($0.bytes, $1.id) > ($1.bytes, $0.id) } }

    mutating func open(app: String, host: String, port: UInt16, isEncrypted: Bool, at time: Date = Date()) -> Int {
        let id = count
        count += 1
        visits.append(Visit(id: id, start: time, app: app, host: host, port: port, isEncrypted: isEncrypted))
        if visits.count > Self.limit {
            visits.removeFirst(Self.limit / 10)
            dropped += Self.limit / 10
        }
        change(app, host) { $0.visits += 1 }
        return id
    }

    /// `app` and `host` again, because the visit itself may be too old to be remembered.
    mutating func move(_ id: Int, app: String, host: String, sent: Int = 0, received: Int = 0) {
        if visits.indices.contains(id - dropped) {
            visits[id - dropped].sent += UInt64(sent)
            visits[id - dropped].received += UInt64(received)
        }
        let added = UInt64(sent + received)
        bytes += added
        users[app]?.bytes += added
        change(app, host) { $0.bytes += added }
    }

    mutating func close(_ id: Int, at time: Date = Date()) {
        if visits.indices.contains(id - dropped), visits[id - dropped].end == nil { visits[id - dropped].end = time }
    }

    private mutating func change(_ app: String, _ host: String, _ change: (inout Place) -> Void) {
        let index = users[app]?.places.firstIndex { $0.host == host }
        if let index { change(&users[app]!.places[index]) } else {
            var place = Place(host: host)
            change(&place)
            users[app, default: User(id: app)].places.append(place)
        }
    }

    /// The visits as a table that every spreadsheet opens.
    func table(name: (String) -> String) -> String {
        let time = DateFormatter()
        time.locale = Locale(identifier: "en_US_POSIX")
        time.dateFormat = "yyyy-MM-dd HH:mm:ss"
        func cell(_ text: String) -> String {
            // A spreadsheet would run a text that starts like this as a formula.
            let safe = "=+-@".contains(text.first ?? " ") ? "'" + text : text
            return safe.contains { ",\"\n\r".contains($0) } ? "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : safe
        }
        let rows = visits.map { visit in
            [
                time.string(from: visit.start), cell(name(visit.app)), cell(visit.host), String(visit.port), visit.isEncrypted ? "yes" : "no",
                String(visit.sent), String(visit.received), visit.end.map { String(format: "%.1f", $0.timeIntervalSince(visit.start)) } ?? "",
                Trackers.isTracker(visit.host) ? "yes" : ""
            ].joined(separator: ",")
        }
        return (["Time,App,Host,Port,Encrypted,Bytes sent,Bytes received,Seconds,Ad tracker"] + rows).joined(separator: "\r\n") + "\r\n"
    }
}
