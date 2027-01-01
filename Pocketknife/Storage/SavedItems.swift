import CoreLocation
import Foundation

struct Place: Codable, Identifiable, Hashable {
    static let unnamed = "Dropped pin"

    var id = UUID()
    var name: String
    var area: String
    var latitude: Double
    var longitude: Double

    init(name: String, area: String, coordinate: CLLocationCoordinate2D) {
        self.name = name
        self.area = area
        latitude = coordinate.latitude
        longitude = coordinate.longitude
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var coordinateText: String { String(format: "%.4f, %.4f", latitude, longitude) }

    func isSameSpot(as other: Place) -> Bool {
        abs(latitude - other.latitude) < 0.00001 && abs(longitude - other.longitude) < 0.00001
    }
}

struct SavedRoute: Codable, Identifiable {
    struct Point: Codable {
        var latitude: Double
        var longitude: Double
    }

    var id = UUID()
    var name: String
    var mode: MovementMode
    var points: [Point]
    var distance: CLLocationDistance
    /// Apple's travel time when the route was made, if it came from Apple Maps.
    var expectedTime: TimeInterval?

    init(name: String, mode: MovementMode, path: [CLLocationCoordinate2D], expectedTime: TimeInterval?) {
        self.name = name
        self.mode = mode
        points = path.map { Point(latitude: $0.latitude, longitude: $0.longitude) }
        distance = RouteGeometry.totalDistance(path)
        self.expectedTime = expectedTime
    }

    var path: [CLLocationCoordinate2D] {
        points.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
    }

    func follows(_ path: [CLLocationCoordinate2D]) -> Bool {
        points.count == path.count && zip(points, path).allSatisfy {
            abs($0.latitude - $1.latitude) < 0.0000001 && abs($0.longitude - $1.longitude) < 0.0000001
        }
    }
}

/// Saved places and routes, kept in one file on this iPhone.
@MainActor
final class SavedItems: ObservableObject {
    static let shared = SavedItems()

    @Published private(set) var places: [Place] = []
    @Published private(set) var routes: [SavedRoute] = []

    private struct Contents: Codable {
        var places: [Place]
        var routes: [SavedRoute]
    }

    private let file = URL.applicationSupportDirectory.appending(path: "saved.json")

    private init() {
        guard let data = try? Data(contentsOf: file),
              let contents = try? JSONDecoder().decode(Contents.self, from: data) else { return }
        places = contents.places
        routes = contents.routes
    }

    func contains(_ place: Place) -> Bool {
        places.contains { $0.isSameSpot(as: place) }
    }

    func toggle(_ place: Place) {
        if contains(place) {
            places.removeAll { $0.isSameSpot(as: place) }
        } else {
            places.insert(place, at: 0)
        }
        write()
    }

    /// Fills in the name of a pin that was saved before its name was known.
    func rename(_ place: Place) {
        guard let index = places.firstIndex(where: { $0.name == Place.unnamed && $0.isSameSpot(as: place) }),
              place.name != Place.unnamed else { return }
        places[index].name = place.name
        places[index].area = place.area
        write()
    }

    func route(along path: [CLLocationCoordinate2D], mode: MovementMode) -> SavedRoute? {
        routes.first { $0.mode == mode && $0.follows(path) }
    }

    func add(_ route: SavedRoute) {
        routes.insert(route, at: 0)
        write()
    }

    func remove(_ place: Place) {
        places.removeAll { $0.id == place.id }
        write()
    }

    func remove(routeWithID id: SavedRoute.ID) {
        routes.removeAll { $0.id == id }
        write()
    }

    private func write() {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(Contents(places: places, routes: routes)).write(to: file, options: .atomic)
        } catch {
            NSLog("[Pocketknife] Couldn’t save: %@", error.localizedDescription)
        }
    }
}
