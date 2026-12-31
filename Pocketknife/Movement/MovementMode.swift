import CoreLocation
import MapKit

/// Ways to move along a route. The starting numbers come from RouteSim (MIT).
enum MovementMode: String, Codable, CaseIterable, Identifiable {
    case walk, bike, drive, bus

    var id: String { rawValue }

    var name: String {
        switch self {
        case .walk: return "Walk"
        case .bike: return "Bike"
        case .drive: return "Drive"
        case .bus: return "Bus"
        }
    }

    var symbol: String {
        switch self {
        case .walk: return "figure.walk"
        case .bike: return "bicycle"
        case .drive: return "car"
        case .bus: return "bus"
        }
    }

    /// Apple Maps has no route drawing for buses, so they follow roads like a car.
    var transport: MKDirectionsTransportType {
        switch self {
        case .walk, .bike: return .walking
        case .drive, .bus: return .automobile
        }
    }

    var pace: Pace {
        switch self {
        case .walk:
            return Pace(cruise: 1.4, top: 2.5, acceleration: 0.5, braking: 0.8, turnFactor: 0.9, jitter: 0.05)
        case .bike:
            return Pace(cruise: 5, top: 8, acceleration: 1, braking: 1.5, turnFactor: 0.7, jitter: 0.08)
        case .drive:
            return Pace(cruise: 13.4, top: 36, acceleration: 2, braking: 2.5, turnFactor: 0.5, jitter: 0.04)
        case .bus:
            return Pace(cruise: 9, top: 22, acceleration: 1.2, braking: 1.8, turnFactor: 0.6, jitter: 0.04)
        }
    }

    /// Uses Apple's travel time, so a motorway is faster than a city street.
    func pace(distance: CLLocationDistance, expectedTime: TimeInterval?) -> Pace {
        var pace = pace
        guard let expectedTime, expectedTime > 0, self == .drive || self == .bus else { return pace }
        let average = distance / expectedTime * (self == .bus ? 0.75 : 1)
        pace.cruise = min(max(average, 4), pace.top)
        return pace
    }
}

/// Speeds are in metres per second.
struct Pace: Equatable {
    var cruise: CLLocationSpeed
    var top: CLLocationSpeed
    var acceleration: Double
    var braking: Double
    /// How much speed is kept through a sharp turn, from 0 to 1.
    var turnFactor: Double
    var jitter: Double
}
