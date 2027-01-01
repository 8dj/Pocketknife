import Foundation

/// The log so far, and the part of it that matches the search and the filter.
struct LogBook: Equatable {
    enum Filter: Hashable {
        case everything
        case errors
        case process(String)
    }

    /// Older lines are forgotten, or the log would fill the memory within minutes.
    static let limit = 5_000
    static let shownLimit = 400

    /// Oldest first.
    private(set) var lines: [LogLine] = []
    /// Newest first.
    private(set) var shown: [LogLine] = []
    /// How many lines each process wrote.
    private(set) var counts: [String: Int] = [:]
    var search = "" { didSet { if search != oldValue { lookAgain() } } }
    var filter = Filter.everything { didSet { if filter != oldValue { lookAgain() } } }

    /// Every process that wrote something, the most talkative first.
    var processes: [String] { counts.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map(\.key) }

    mutating func add(_ batch: [LogLine]) {
        lines += batch
        if lines.count > Self.limit { lines.removeFirst(lines.count - Self.limit) }
        for line in batch { counts[line.process, default: 0] += 1 }
        shown = Array((batch.filter(matches).reversed() + shown).prefix(Self.shownLimit))
    }

    mutating func clear() {
        lines = []
        shown = []
        counts = [:]
    }

    /// Everything that matches, oldest first, for a file.
    func text() -> String {
        let clock = DateFormatter()
        clock.locale = Locale(identifier: "en_US_POSIX")
        clock.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return lines.filter(matches).map { line in
            let level: String
            switch line.level {
            case .error: level = "Error"
            case .debug: level = "Debug"
            case .normal: level = "Note"
            }
            return "\(clock.string(from: line.time)) \(level) \(line.process): \(line.text)"
        }
        .joined(separator: "\n")
    }

    private mutating func lookAgain() {
        shown = Array(lines.reversed().lazy.filter(matches).prefix(Self.shownLimit))
    }

    private func matches(_ line: LogLine) -> Bool {
        switch filter {
        case .everything: break
        case .errors: guard line.level == .error else { return false }
        case .process(let name): guard line.process == name else { return false }
        }
        guard !search.isEmpty else { return true }
        return line.text.range(of: search, options: .caseInsensitive) != nil
            || line.process.range(of: search, options: .caseInsensitive) != nil
    }
}
