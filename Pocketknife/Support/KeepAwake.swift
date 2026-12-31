import CoreLocation
import UIKit

/// Holds the app awake while something is running, using silent audio and low-power
/// location updates. Based on StikDebug's keep-alive services (AGPL-3.0).
@MainActor
final class KeepAwake {
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    private var isHeld = false
    /// Pairing and a fake location can overlap, so the services stop with the last holder.
    private static var holders = 0
    /// Pairing must survive the trip to Settings whatever the person's preference is.
    private let isRequired: Bool

    init(required: Bool = false) {
        isRequired = required
    }

    func hold() {
        guard !isHeld, isRequired || Preferences.keepRunning else { return }
        isHeld = true
        Self.holders += 1
        if Self.holders == 1 {
            BackgroundAudioManager.shared.start()
            BackgroundLocation.shared.start()
        }
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Pocketknife") { [weak self] in
            // The system calls this on the main thread.
            MainActor.assumeIsolated { self?.endBackgroundTask() }
        }
    }

    func release() {
        guard isHeld else { return }
        isHeld = false
        Self.holders -= 1
        if Self.holders == 0 {
            BackgroundAudioManager.shared.stop()
            BackgroundLocation.shared.stop()
        }
        endBackgroundTask()
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }
}

/// Coarse location updates whose only job is to keep the app running in the background.
@MainActor
private final class BackgroundLocation: NSObject, CLLocationManagerDelegate {
    static let shared = BackgroundLocation()

    private let manager = CLLocationManager()
    private var wantsUpdates = false

    private override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyThreeKilometers
        manager.distanceFilter = CLLocationDistanceMax
        manager.pausesLocationUpdatesAutomatically = false
    }

    func start() {
        wantsUpdates = true
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            manager.allowsBackgroundLocationUpdates = true
            manager.startUpdatingLocation()
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        default:
            break
        }
    }

    func stop() {
        wantsUpdates = false
        manager.stopUpdatingLocation()
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated {
            if wantsUpdates { start() }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {}
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}
