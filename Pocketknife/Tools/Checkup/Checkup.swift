import Foundation

/// One part of the iPhone that can be tried out.
enum CheckupTest: String, CaseIterable, Codable, Identifiable {
    case screen, touch, speakers, mics, cameras, flash, vibration, faceID, motion, compass, buttons, gps

    var id: String { rawValue }

    var title: String {
        switch self {
        case .screen: return "Screen"
        case .touch: return "Touch"
        case .speakers: return "Speakers"
        case .mics: return "Mics"
        case .cameras: return "Cameras"
        case .flash: return "Flash"
        case .vibration: return "Vibration"
        case .faceID: return Biometry.name
        case .motion: return "Motion"
        case .compass: return "Compass"
        case .buttons: return "Buttons"
        case .gps: return "GPS"
        }
    }

    var symbol: String {
        switch self {
        case .screen: return "iphone"
        case .touch: return "hand.tap"
        case .speakers: return "speaker.wave.2"
        case .mics: return "mic"
        case .cameras: return "camera"
        case .flash: return "bolt"
        case .vibration: return "iphone.radiowaves.left.and.right"
        case .faceID: return Biometry.symbol
        case .motion: return "gyroscope"
        case .compass: return "safari"
        case .buttons: return "button.vertical.left.press"
        case .gps: return "location"
        }
    }
}

/// What came out so far. It is kept, so a checkup can be finished another day.
struct CheckupReport: Codable, Equatable {
    struct Entry: Codable, Equatable {
        let isGood: Bool
        /// What was wrong, in a few words.
        let note: String?
        let date: Date
    }

    private(set) var entries: [String: Entry] = [:]

    func entry(for test: CheckupTest) -> Entry? { entries[test.rawValue] }

    mutating func note(_ test: CheckupTest, isGood: Bool, note: String? = nil, at date: Date = .now) {
        entries[test.rawValue] = Entry(isGood: isGood, note: isGood ? nil : note, date: date)
    }

    var good: Int { entries.values.filter(\.isGood).count }
    var problems: [CheckupTest] { CheckupTest.allCases.filter { entry(for: $0)?.isGood == false } }
    var left: [CheckupTest] { CheckupTest.allCases.filter { entry(for: $0) == nil } }

    var title: String {
        switch (good, problems.count) {
        case (0, 0): return "Check every part"
        case (let good, 0): return left.isEmpty ? "Everything works" : "\(good) good so far"
        case (let good, 1): return "\(good) good, 1 problem"
        case (let good, let bad): return "\(good) good, \(bad) problems"
        }
    }

    var summary: String {
        let wrong = problems.compactMap { entry(for: $0)?.note }.first.map { $0 + ". " } ?? ""
        switch left.count {
        case CheckupTest.allCases.count: return "12 short tests. Good before buying or selling one."
        case 0: return wrong.isEmpty ? "All 12 tests passed." : wrong + "All tests are done."
        case 1: return wrong + "1 test left."
        case let count: return wrong + "\(count) tests left."
        }
    }

    // MARK: - Storage

    static func load(from defaults: UserDefaults = .standard) -> CheckupReport {
        defaults.data(forKey: "checkup").flatMap { try? JSONDecoder().decode(CheckupReport.self, from: $0) } ?? CheckupReport()
    }

    func save(to defaults: UserDefaults = .standard) { defaults.set(try? JSONEncoder().encode(self), forKey: "checkup") }
}

/// Which squares of a grid a finger went over. Fast fingers skip some, so the line between two touches counts.
struct TouchGrid: Equatable {
    let columns: Int
    let rows: Int
    private(set) var hit: Set<Int> = []
    private var last: (x: Double, y: Double)?

    init(columns: Int, rows: Int) {
        self.columns = columns
        self.rows = rows
    }

    var left: Int { columns * rows - hit.count }

    /// Both from 0 to 1, across the whole grid.
    mutating func touch(x: Double, y: Double) {
        let from = last ?? (x, y)
        let steps = max(1, Int(max(abs(x - from.x) * Double(columns), abs(y - from.y) * Double(rows)) * 2))
        for step in 0...steps {
            let part = Double(step) / Double(steps)
            let column = Int((from.x + (x - from.x) * part) * Double(columns)), row = Int((from.y + (y - from.y) * part) * Double(rows))
            if (0..<columns).contains(column), (0..<rows).contains(row) { hit.insert(row * columns + column) }
        }
        last = (x, y)
    }

    mutating func lift() { last = nil }

    static func == (left: TouchGrid, right: TouchGrid) -> Bool { left.hit == right.hit && left.columns == right.columns && left.rows == right.rows }
}
