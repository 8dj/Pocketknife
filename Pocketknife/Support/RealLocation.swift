import Combine
import CoreLocation

/// The iPhone's true location. While a fake location is on, iOS hands the fake one to
/// every app including this one, so updates are ignored until it is off again.
@MainActor
final class RealLocation: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = RealLocation()

    @Published private(set) var coordinate: CLLocationCoordinate2D?
    @Published private(set) var isDenied = false

    private let manager = CLLocationManager()
    private var isFrozen = false
    private var wantsUpdates = false

    private override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        manager.distanceFilter = 10
    }

    func start() {
        wantsUpdates = true
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse:
            isDenied = false
            manager.startUpdatingLocation()
        default:
            isDenied = true
        }
    }

    func stop() {
        wantsUpdates = false
        manager.stopUpdatingLocation()
    }

    func freeze() { isFrozen = true }

    /// iOS keeps reporting the fake spot for a moment after it is turned off.
    func unfreezeSoon() {
        Task {
            try? await Task.sleep(for: .seconds(3))
            guard !LocationModel.shared.isFaking else { return }
            isFrozen = false
            // Updates only come after moving, so this asks for a fresh one.
            guard wantsUpdates else { return }
            manager.stopUpdatingLocation()
            start()
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated {
            if wantsUpdates { start() }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last else { return }
        MainActor.assumeIsolated {
            guard !isFrozen else { return }
            // iOS marks fixes that software made up. Those are never the real location.
            if latest.sourceInformation?.isSimulatedBySoftware == true { return }
            coordinate = latest.coordinate
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}
