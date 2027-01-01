import Combine
import CoreLocation
import MapKit
import SwiftUI

/// Everything the location changer knows. It is shared so a fake location keeps going
/// when its screen closes, and so the Tools screen can show it.
@MainActor
final class LocationModel: ObservableObject {
    static let shared = LocationModel()

    enum Tab: Hashable { case spot, route, saved }
    enum Fake { case spot(Place), route }

    /// Asks the map to show something. The map itself keeps track of where it is.
    struct MapRequest: Equatable {
        let id = UUID()
        let position: MapCameraPosition
    }

    @Published var tab: Tab = .spot
    @Published private(set) var mapRequest: MapRequest?
    /// Where the map was left, so that it opens there again.
    var lastCamera: MapCamera?
    @Published var problem: String?
    @Published private(set) var isWorking = false

    /// What the iPhone is being told right now. Nil means it uses its real location.
    @Published private(set) var fake: Fake?
    @Published private(set) var fakeCoordinate: CLLocationCoordinate2D?
    var isFaking: Bool { fake != nil }

    // Spot
    @Published private(set) var selection: Place?

    // Route
    @Published private(set) var start: Place?
    @Published private(set) var end: Place?
    @Published private(set) var path: [CLLocationCoordinate2D] = []
    @Published private(set) var mode: MovementMode = .drive
    @Published private(set) var player = RoutePlayer()
    @Published private(set) var isPlaying = false
    @Published private(set) var isRouting = false
    @Published private(set) var isStraightLine = false
    @Published private(set) var isPickingStart = false
    @Published private(set) var multiplier = 1.0
    @Published private(set) var routeName: String?

    private var expectedTime: TimeInterval?
    /// The start was filled in rather than picked, so it has to follow the iPhone.
    private var isStartAutomatic = false
    /// Changing how to move looks up a new route, and a moving iPhone should carry on after it.
    private var continuesAfterRouting = false
    /// Sends the location on the next tick instead of waiting for the next reminder.
    private var sendsSoon = false
    /// Saved and imported routes keep their own shape instead of asking Apple Maps for one.
    private var isFixedPath = false
    private var routing: Task<Void, Never>?
    private var naming: Task<Void, Never>?
    private var ticker: Task<Void, Never>?
    private let keepAwake = KeepAwake()
    private let real = RealLocation.shared

    private init() {}

    var isOnRoute: Bool {
        if case .route = fake { return true }
        return false
    }

    var fakePlace: Place? {
        if case .spot(let place) = fake { return place }
        return nil
    }

    var isRouteSaved: Bool { SavedItems.shared.route(along: path, mode: mode) != nil }

    /// The selected place is where the iPhone already pretends to be.
    var isSelectionActive: Bool {
        guard let fakePlace, let selection else { return false }
        return fakePlace.isSameSpot(as: selection)
    }

    // MARK: - Choosing places

    func tapped(_ coordinate: CLLocationCoordinate2D) {
        // A stray tap shouldn't throw away a route that is running.
        if tab == .route, isOnRoute { return }
        choose(Place(name: Place.unnamed, area: "", coordinate: coordinate))
        naming?.cancel()
        naming = Task {
            let named = await PlaceNamer.place(at: coordinate)
            guard !Task.isCancelled else { return }
            rename(to: named)
        }
    }

    func choose(_ place: Place, movingCamera: Bool = false) {
        naming?.cancel()
        if movingCamera { focus(on: [place.coordinate]) }
        switch tab {
        case .spot, .saved:
            tab = .spot
            selection = place
        case .route:
            guard !isOnRoute else {
                problem = "Stop the current route first."
                return
            }
            leaveFixedPath()
            if isPickingStart {
                start = place
                isStartAutomatic = false
                isPickingStart = false
            } else {
                end = place
            }
            findRoute()
        }
    }

    private func rename(to named: Place) {
        if let selection, selection.isSameSpot(as: named) { self.selection = named }
        if let start, start.isSameSpot(as: named) { self.start = named }
        if let end, end.isSameSpot(as: named) { self.end = named }
        if case .spot(let place) = fake, place.isSameSpot(as: named) { fake = .spot(named) }
        // It may have been saved before its name was known.
        SavedItems.shared.rename(named)
    }

    func focus(on coordinates: [CLLocationCoordinate2D]) {
        guard let first = coordinates.first else { return }
        guard coordinates.count > 1 else {
            mapRequest = MapRequest(position: .camera(MapCamera(centerCoordinate: first, distance: 2_500)))
            return
        }
        let rect = coordinates.reduce(MKMapRect.null) {
            $0.union(MKMapRect(origin: MKMapPoint($1), size: MKMapSize(width: 1, height: 1)))
        }
        // Extra room, because panels cover the top and bottom of the map.
        mapRequest = MapRequest(position: .rect(rect.insetBy(dx: -rect.width * 0.3 - 500, dy: -rect.height * 0.9 - 500)))
    }

    // MARK: - Spot

    func setLocation() {
        guard let selection else { return }
        perform {
            try await self.beginFaking(.spot(selection), at: selection.coordinate, moving: false)
        }
    }

    func useRealLocation() {
        perform {
            self.stopTicking()
            self.isPlaying = false
            do {
                try await LocationLink.shared.clear()
            } catch {
                // Still fake, so keep saying so and let the person try again.
                self.startTicking()
                throw Connection.Problem(message: "Couldn’t turn it off. Check that LocalDevVPN is on and try again. Restarting your iPhone also brings your real location back.")
            }
            self.fake = nil
            self.fakeCoordinate = nil
            self.player.seek(to: 0)
            self.keepAwake.release()
            self.real.unfreezeSoon()
        }
    }

    // MARK: - Route

    func pickStart() {
        guard !isOnRoute else { return }
        isPickingStart = true
    }

    func cancelPickingStart() {
        isPickingStart = false
        // Without a route, the end would stay on the map with nothing to go with it.
        if path.isEmpty { end = nil }
    }

    func setMode(_ newMode: MovementMode) {
        guard newMode != mode else { return }
        mode = newMode
        if isFixedPath {
            let progress = player.progress
            rebuildPlayer()
            player.seek(to: progress)
            return
        }
        guard end != nil else { return }
        if isOnRoute {
            // Changing halfway means a new route from here, not from the beginning.
            isStartAutomatic = true
            continuesAfterRouting = continuesAfterRouting || isPlaying
            isPlaying = false
        }
        findRoute()
    }

    func nextSpeed() {
        let speeds = [1.0, 2, 5, 10]
        multiplier = speeds[((speeds.firstIndex(of: multiplier) ?? 0) + 1) % speeds.count]
    }

    func seek(to progress: Double) {
        player.seek(to: progress)
        if isOnRoute, let position = player.position {
            fakeCoordinate = position
            sendsSoon = true
        }
    }

    func playOrPause() {
        if isPlaying {
            isPlaying = false
            return
        }
        guard !player.isEmpty else { return }
        if player.isFinished { player.seek(to: 0) }
        guard let position = player.position else { return }
        perform {
            try await self.beginFaking(.route, at: position, moving: true)
        }
    }

    func open(_ route: SavedRoute) {
        load(name: route.name, mode: route.mode, path: route.path, expectedTime: route.expectedTime)
    }

    func importRoute(from url: URL) {
        do {
            let path = try RouteImporter.parse(url: url)
            guard path.count > 1 else {
                problem = "That file only has one point, so there’s no route in it."
                return
            }
            load(name: url.deletingPathExtension().lastPathComponent, mode: mode, path: path, expectedTime: nil)
        } catch {
            problem = error.localizedDescription
        }
    }

    func toggleSavedRoute() {
        guard path.count > 1 else { return }
        if let saved = SavedItems.shared.route(along: path, mode: mode) {
            SavedItems.shared.remove(routeWithID: saved.id)
            return
        }
        let name = routeName ?? end.map { "To \($0.name)" } ?? "Route"
        SavedItems.shared.add(SavedRoute(name: name, mode: mode, path: path, expectedTime: expectedTime))
    }

    func clearRoute() {
        guard !isOnRoute else { return }
        leaveFixedPath()
        start = nil
        end = nil
        isPickingStart = false
        clearPath()
    }

    private func load(name: String, mode: MovementMode, path: [CLLocationCoordinate2D], expectedTime: TimeInterval?) {
        guard !isOnRoute else {
            problem = "Stop the current route first."
            return
        }
        routing?.cancel()
        isRouting = false
        isPickingStart = false
        isStraightLine = false
        isFixedPath = true
        routeName = name
        start = nil
        end = nil
        self.mode = mode
        self.path = path
        self.expectedTime = expectedTime
        rebuildPlayer()
        tab = .route
        focus(on: path)
    }

    private func leaveFixedPath() {
        guard isFixedPath else { return }
        isFixedPath = false
        routeName = nil
        clearPath()
    }

    private func clearPath() {
        routing?.cancel()
        isRouting = false
        path = []
        expectedTime = nil
        isStraightLine = false
        player = RoutePlayer()
    }

    private func rebuildPlayer() {
        let distance = RouteGeometry.totalDistance(path)
        player = RoutePlayer(route: path, pace: mode.pace(distance: distance, expectedTime: expectedTime))
    }

    private func findRoute() {
        guard let end = self.end else { return }
        if self.start == nil || isStartAutomatic {
            // Leave from wherever the iPhone is now, real or not.
            if let here = fakeCoordinate ?? real.coordinate {
                self.start = Place(name: Self.hereName, area: "", coordinate: here)
                isStartAutomatic = true
            } else if self.start == nil {
                isPickingStart = true
                return
            }
        }
        guard let start = self.start else { return }
        clearPath()
        isRouting = true
        let mode = self.mode
        routing = Task {
            let request = MKDirections.Request()
            request.source = MKMapItem(placemark: MKPlacemark(coordinate: start.coordinate))
            request.destination = MKMapItem(placemark: MKPlacemark(coordinate: end.coordinate))
            request.transportType = mode.transport
            let route = try? await MKDirections(request: request).calculate().routes.first
            guard !Task.isCancelled else { return }

            path = route?.polyline.coordinates ?? [start.coordinate, end.coordinate]
            expectedTime = route?.expectedTravelTime
            isStraightLine = route == nil
            isRouting = false
            rebuildPlayer()
            isPlaying = continuesAfterRouting && isOnRoute
            continuesAfterRouting = false
            focus(on: path)
        }
    }

    // MARK: - Keeping it going

    private func beginFaking(_ fake: Fake, at coordinate: CLLocationCoordinate2D, moving: Bool) async throws {
        try await Connection.shared.requireReady()
        // Otherwise the previous location could be sent once more, after the new one.
        stopTicking()
        do {
            try await LocationLink.shared.set(coordinate)
        } catch {
            if isFaking { startTicking() }
            throw error
        }
        real.freeze()
        self.fake = fake
        fakeCoordinate = coordinate
        isPlaying = moving
        keepAwake.hold()
        startTicking()
    }

    /// The switch in Settings counts right away, also for a location that is already on.
    func keepRunningChanged() {
        guard isFaking else { return }
        if Preferences.keepRunning { keepAwake.hold() } else { keepAwake.release() }
    }

    private func startTicking() {
        ticker?.cancel()
        ticker = Task {
            let clock = ContinuousClock()
            var last = clock.now
            var idleSeconds = 0
            var failures = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, isFaking else { return }
                let now = clock.now
                let elapsed = Double(last.duration(to: now).components.seconds)
                    + Double(last.duration(to: now).components.attoseconds) / 1e18
                last = now

                if isPlaying {
                    // After a long pause by iOS, carry on from here instead of jumping ahead.
                    player.advance(seconds: min(elapsed, 3), multiplier: multiplier)
                    if let position = player.position { fakeCoordinate = position }
                    if player.isFinished { isPlaying = false }
                } else {
                    // iOS drifts back to the real location unless it is reminded.
                    idleSeconds += 1
                    guard sendsSoon || idleSeconds >= 4 else { continue }
                }
                idleSeconds = 0
                sendsSoon = false

                guard let coordinate = fakeCoordinate else { continue }
                do {
                    try await LocationLink.shared.set(coordinate)
                    if failures >= 3 {
                        if problem == Self.droppedMessage { problem = nil }
                        Connection.shared.check()
                    }
                    failures = 0
                } catch {
                    failures += 1
                    if failures == 3, !Task.isCancelled {
                        problem = Self.droppedMessage
                        Connection.shared.check()
                    }
                }
            }
        }
    }

    static let hereName = "Where you are"
    private static let droppedMessage = "The connection dropped, so your fake location may be off. Check that LocalDevVPN is on. Pocketknife keeps trying."

    private func stopTicking() {
        ticker?.cancel()
        ticker = nil
    }

    private func perform(_ work: @escaping @MainActor () async throws -> Void) {
        guard !isWorking else { return }
        isWorking = true
        Task {
            do {
                try await work()
            } catch {
                problem = error.localizedDescription
            }
            isWorking = false
        }
    }
}

extension MKPolyline {
    var coordinates: [CLLocationCoordinate2D] {
        var result = [CLLocationCoordinate2D](repeating: kCLLocationCoordinate2DInvalid, count: pointCount)
        getCoordinates(&result, range: NSRange(location: 0, length: pointCount))
        return result
    }
}
