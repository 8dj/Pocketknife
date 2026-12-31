import CoreLocation

// From RouteSim (MIT). Trimmed for Pocketknife.

// MARK: - Pure movement dynamics (no state, no side effects)

enum DrivingDynamics {

    // MARK: - Speed ramping

    /// Step speed toward `target` using acceleration or braking, scaled by `dt`.
    static func nextSpeed(
        current: CLLocationSpeed,
        target: CLLocationSpeed,
        acceleration: Double,
        braking: Double,
        dt: TimeInterval
    ) -> CLLocationSpeed {
        if current < target {
            return min(current + acceleration * dt, target)
        } else if current > target {
            return max(current - braking * dt, target)
        }
        return current
    }

    // MARK: - Turn speed reduction

    /// Reduce cruise speed for an upcoming turn.
    /// Sharp turns (angle ≥ 90°) reduce to `factor * cruise`; gradual turns are proportional.
    static func turnTargetSpeed(
        baseCruise: CLLocationSpeed,
        upcomingTurnAngle: Double,
        factor: Double
    ) -> CLLocationSpeed {
        guard upcomingTurnAngle > 15 else { return baseCruise }
        let normalized = min(upcomingTurnAngle / 90.0, 1.0)
        let reduction  = 1.0 - (1.0 - factor) * normalized
        return baseCruise * reduction
    }

    // MARK: - Jitter

    /// Apply random noise ±`jitterFraction` to `speed` so motion doesn't look robotic.
    static func applyJitter(speed: CLLocationSpeed, jitter: Double) -> CLLocationSpeed {
        guard jitter > 0, speed > 0 else { return speed }
        let delta = speed * jitter * Double.random(in: -1...1)
        return max(0, speed + delta)
    }
}
