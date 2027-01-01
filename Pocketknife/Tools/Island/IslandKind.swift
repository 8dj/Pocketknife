import Foundation

/// What the island can pretend to be.
enum IslandKind: String, CaseIterable, Codable, Identifiable {
    case delivery, ride, flight, music, timer, countdown, text

    var id: String { rawValue }

    var title: String {
        switch self {
        case .delivery: return "Delivery"
        case .ride: return "Ride"
        case .flight: return "Flight"
        case .music: return "Now playing"
        case .timer: return "Timer"
        case .countdown: return "Countdown"
        case .text: return "Custom text"
        }
    }

    var subtitle: String {
        switch self {
        case .delivery: return "An order on its way, from anywhere"
        case .ride: return "A driver coming to you"
        case .flight: return "From the gate to landing"
        case .music: return "Any song you type"
        case .timer: return "A live countdown ring"
        case .countdown: return "Days until a date"
        case .text: return "Anything you type"
        }
    }

    var layout: IslandContent.Layout {
        switch self {
        case .delivery, .ride, .flight: return .journey
        case .music: return .player
        case .timer: return .timer
        case .countdown: return .days
        case .text: return .text
        }
    }

    /// What each field is for.
    var nameLabel: String {
        switch self {
        case .delivery: return "Restaurant or app"
        case .ride: return "Driver or app"
        case .flight: return "Where from and to"
        case .music: return "Song"
        case .timer: return "What for"
        case .countdown: return "What you’re waiting for"
        case .text: return "Your text"
        }
    }

    var detailLabel: String? {
        switch self {
        case .delivery: return "Small line, like the order"
        case .ride: return "Small line, like the plate"
        case .flight: return "Small line, like the gate"
        case .music: return "Artist"
        case .timer, .countdown, .text: return nil
        }
    }

    var symbols: [String] {
        switch self {
        case .delivery: return ["takeoutbag.and.cup.and.straw.fill", "bag.fill", "scooter", "shippingbox.fill", "cart.fill", "fork.knife", "cup.and.saucer.fill", "birthday.cake.fill"]
        case .ride: return ["car.fill", "car.side.fill", "bus.fill", "bicycle", "scooter", "figure.wave"]
        case .flight: return ["airplane", "airplane.departure", "ferry.fill", "tram.fill", "globe"]
        case .music: return ["music.note", "mic.fill", "headphones", "guitars.fill", "radio.fill"]
        case .timer: return []
        case .countdown: return ["calendar", "gift.fill", "graduationcap.fill", "sun.max.fill", "heart.fill", "suitcase.fill"]
        case .text: return ["sparkles", "star.fill", "heart.fill", "bolt.fill", "moon.fill", "flame.fill", "message.fill", "crown.fill"]
        }
    }

    var standard: IslandSettings {
        switch self {
        case .delivery:
            return IslandSettings(
                name: "Burger Place", detail: "2 items", steps: ["Preparing your order", "On the way", "Almost there", "Enjoy your meal"],
                minutes: 25, symbol: symbols[0], color: 0x4ADE80
            )
        case .ride:
            return IslandSettings(
                name: "Sam", detail: "White sedan · ABC 123", steps: ["On the way to you", "Arriving soon", "Your ride is here"],
                minutes: 6, symbol: symbols[0], color: 0x60A5FA
            )
        case .flight:
            return IslandSettings(
                name: "CDG → JFK", detail: "Gate B22 · Seat 14A", steps: ["Boarding", "In the air", "Landing soon", "Landed"],
                minutes: 120, symbol: symbols[0], color: 0x38BDF8
            )
        case .music: return IslandSettings(name: "Purple Hour", detail: "The Pocketknives", steps: [], minutes: 3, symbol: symbols[0], color: 0xF472B6)
        case .timer: return IslandSettings(name: "Timer", detail: "", steps: [], minutes: 5, symbol: "timer", color: 0xB9ADFE)
        case .countdown:
            let date = Calendar.current.date(byAdding: .day, value: 30, to: Calendar.current.startOfDay(for: .now)) ?? .now
            return IslandSettings(name: "The big day", detail: "", steps: [], minutes: 0, date: date, symbol: symbols[0], color: 0xB9ADFE)
        case .text: return IslandSettings(name: "Hello", detail: "", steps: [], minutes: 0, symbol: symbols[0], color: 0xB9ADFE)
        }
    }
}

/// What was typed and picked for one of them.
struct IslandSettings: Codable, Equatable {
    var name: String
    var detail: String
    /// The last one is what it says at the end.
    var steps: [String]
    var minutes: Int
    var date = Date.now
    var symbol: String
    var color: UInt32
    var picture: Data?

    /// More wouldn't be seen, and all of it has to fit into 4 KB.
    static let longestText = 80

    /// Where one step ends and the next begins. The last one before the end is short, like in real life.
    var stops: [Double] {
        let parts = steps.count - 1
        return parts < 2 ? [] : (1..<parts).map { Double($0) * 0.85 / Double(parts - 1) }
    }

    func content(for kind: IslandKind, start: Date, length: TimeInterval? = nil, at now: Date) -> IslandContent {
        func short(_ text: String) -> String { String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.longestText)) }
        var content = IslandContent(layout: kind.layout)
        content.title = short(name)
        content.detail = short(detail)
        content.symbol = symbol
        content.color = color
        content.picture = picture
        content.start = start
        content.end = kind == .countdown ? date : start.addingTimeInterval(length ?? Double(max(1, minutes)) * 60)
        content.stops = stops
        let passed = now.timeIntervalSince(start) / max(1, content.end.timeIntervalSince(start))
        content.status = short(steps.isEmpty ? "" : passed >= 1 ? steps[steps.count - 1] : steps[min(stops.filter { $0 <= passed }.count, steps.count - 1)])
        content.lastStatus = short(steps.last ?? "")
        return content
    }
}
