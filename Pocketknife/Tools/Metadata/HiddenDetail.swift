import Foundation

/// Something a file says about where, when, how or by whom it was made.
struct HiddenDetail: Identifiable, Hashable {
    enum Kind: Int, Comparable {
        case place, person, date, device, software, text, identifier

        static func < (left: Kind, right: Kind) -> Bool { left.rawValue < right.rawValue }
    }

    let kind: Kind
    let title: String
    let value: String
    /// Only for places, to look up their name.
    var latitude: Double?
    var longitude: Double?

    var id: String { title + value }

    init(_ kind: Kind, _ title: String, _ value: String, latitude: Double? = nil, longitude: Double? = nil) {
        self.kind = kind
        self.title = title
        self.value = value
        self.latitude = latitude
        self.longitude = longitude
    }

    /// Nil when there is nothing to say.
    init?(_ kind: Kind, _ title: String, optional value: String?) {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters)), !value.isEmpty else { return nil }
        self.init(kind, title, value)
    }
}

enum CleaningError: LocalizedError {
    case unreadable
    case unsupported
    case incomplete

    var errorDescription: String? {
        switch self {
        case .unreadable: return "This file is damaged or locked with a password, so Pocketknife can’t read it."
        case .unsupported: return "Pocketknife can’t clean this kind of file."
        case .incomplete: return "Pocketknife couldn’t remove everything from this file, so it didn’t save a copy."
        }
    }
}
