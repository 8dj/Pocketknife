import CoreLocation
import Foundation

/// Works out where along a route the iPhone is, one second at a time.
/// It has no timer and sends nothing, so it can be tested on its own.
/// Based on RouteSim's RoutePlayer (MIT).
struct RoutePlayer {
    private(set) var points: [CLLocationCoordinate2D] = []
    private var distances: [CLLocationDistance] = []
    private var segmentSpeeds: [CLLocationSpeed] = []
    private var pace = MovementMode.walk.pace

    private(set) var travelled: CLLocationDistance = 0
    private(set) var speed: CLLocationSpeed = 0

    var length: CLLocationDistance { distances.last ?? 0 }
    var progress: Double { length > 0 ? min(travelled / length, 1) : 0 }
    var isFinished: Bool { length > 0 && travelled >= length }
    var isEmpty: Bool { length <= 0 }

    var position: CLLocationCoordinate2D? {
        guard let first = points.first else { return nil }
        guard points.count > 1 else { return first }
        return RouteGeometry.position(at: travelled, coords: points, cumulative: distances).coordinate
    }

    init() {}

    init(route: [CLLocationCoordinate2D], pace: Pace) {
        // Short steps only matter around turns. A line between continents would be millions of them.
        let step = max(20, RouteGeometry.totalDistance(route) / 20_000)
        points = RouteGeometry.densify(route, maxStepMeters: step)
        distances = RouteGeometry.cumulativeDistances(points)
        self.pace = pace
        guard points.count > 1 else { return }
        segmentSpeeds = (0..<(points.count - 1)).map { index in
            DrivingDynamics.turnTargetSpeed(
                baseCruise: pace.cruise,
                upcomingTurnAngle: RouteGeometry.turnAngle(at: index + 1, coords: points),
                factor: pace.turnFactor
            )
        }
    }

    mutating func seek(to progress: Double) {
        travelled = min(max(progress, 0), 1) * length
        speed = 0
    }

    /// Moves forward by `seconds`, counted at `multiplier` times normal speed.
    mutating func advance(seconds: TimeInterval = 1, multiplier: Double = 1) {
        guard !isEmpty, !isFinished, !segmentSpeeds.isEmpty else { return }
        // Small steps keep turns slow even at 10x.
        let steps = max(1, Int((seconds * multiplier).rounded(.up)))
        let step = seconds * multiplier / Double(steps)
        for _ in 0..<steps where travelled < length {
            speed = DrivingDynamics.nextSpeed(
                current: speed,
                target: min(segmentSpeeds[segment()], pace.top),
                acceleration: pace.acceleration,
                braking: pace.braking,
                dt: step
            )
            let moving = DrivingDynamics.applyJitter(speed: speed, jitter: pace.jitter)
            travelled = min(travelled + moving * step, length)
        }
    }

    private func segment() -> Int {
        var low = 0
        var high = segmentSpeeds.count - 1
        while low < high {
            let middle = (low + high) / 2
            if distances[middle + 1] <= travelled { low = middle + 1 } else { high = middle }
        }
        return low
    }
}
