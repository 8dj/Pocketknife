import CoreLocation
import XCTest

final class RoutePlayerTests: XCTestCase {
    /// Straight north for about 1.1 km.
    private let road = [
        CLLocationCoordinate2D(latitude: 0, longitude: 0),
        CLLocationCoordinate2D(latitude: 0.01, longitude: 0)
    ]

    func testReachesTheEndAndStaysThere() {
        var player = RoutePlayer(route: road, pace: MovementMode.drive.pace)
        for _ in 0..<600 { player.advance() }
        XCTAssertTrue(player.isFinished)
        XCTAssertEqual(player.progress, 1)
        XCTAssertEqual(player.position!.latitude, 0.01, accuracy: 0.000001)
    }

    func testStartsFromAStandstill() {
        var player = RoutePlayer(route: road, pace: MovementMode.walk.pace)
        player.advance()
        XCTAssertGreaterThan(player.travelled, 0)
        XCTAssertLessThan(player.travelled, 1)
    }

    func testNeverPassesTopSpeedAtAnyMultiplier() {
        for multiplier in [1.0, 2, 5, 10] {
            var player = RoutePlayer(route: road, pace: MovementMode.bike.pace)
            for _ in 0..<20 {
                let before = player.travelled
                player.advance(multiplier: multiplier)
                XCTAssertLessThanOrEqual(player.travelled - before, MovementMode.bike.pace.top * multiplier * 1.1)
            }
        }
    }

    func testSeekingStaysInsideTheRoute() {
        var player = RoutePlayer(route: road, pace: MovementMode.walk.pace)
        player.seek(to: 0.5)
        XCTAssertEqual(player.progress, 0.5, accuracy: 0.0001)
        player.seek(to: 4)
        XCTAssertEqual(player.progress, 1)
        player.seek(to: -1)
        XCTAssertEqual(player.progress, 0)
    }

    func testEmptyAndSinglePointRoutesDoNothing() {
        for route in [[], [road[0]], [road[0], road[0]]] {
            var player = RoutePlayer(route: route, pace: MovementMode.walk.pace)
            player.advance()
            XCTAssertTrue(player.isEmpty)
            XCTAssertFalse(player.isFinished)
            XCTAssertEqual(player.progress, 0)
        }
    }

    func testDrivingFollowsTravelTimeFromAppleMaps() {
        XCTAssertEqual(MovementMode.drive.pace(distance: 10_000, expectedTime: 400).cruise, 25, accuracy: 0.001)
        XCTAssertEqual(MovementMode.walk.pace(distance: 10_000, expectedTime: 400), MovementMode.walk.pace)
        XCTAssertLessThanOrEqual(MovementMode.drive.pace(distance: 10_000, expectedTime: 1).cruise, MovementMode.drive.pace.top)
    }
}

final class RouteImporterTests: XCTestCase {
    private func parse(_ text: String, as type: String) throws -> [CLLocationCoordinate2D] {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).\(type)")
        try Data(text.utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        return try RouteImporter.parse(url: url)
    }

    func testGPX() throws {
        let points = try parse("""
        <gpx version="1.1"><trk><trkseg><trkpt lat="35.1" lon="139.1"/><trkpt lat="35.2" lon="139.2"/></trkseg></trk></gpx>
        """, as: "gpx")
        XCTAssertEqual(points.map(\.latitude), [35.1, 35.2])
        XCTAssertEqual(points.map(\.longitude), [139.1, 139.2])
    }

    func testKML() throws {
        let points = try parse("<kml><LineString><coordinates>139.1,35.1,0 139.2,35.2,0</coordinates></LineString></kml>", as: "kml")
        XCTAssertEqual(points.map(\.latitude), [35.1, 35.2])
    }

    func testGeoJSONPointsAreNotRepeated() throws {
        let points = try parse("""
        {"type":"FeatureCollection","features":[{"type":"Feature","properties":{},"geometry":{"type":"LineString","coordinates":[[139.1,35.1],[139.2,35.2]]}}]}
        """, as: "geojson")
        XCTAssertEqual(points.map(\.latitude), [35.1, 35.2])
    }

    func testPlacesNextToTheRouteAreLeftOut() throws {
        let gpx = try parse("""
        <gpx><wpt lat="10" lon="10"/><trk><trkseg><trkpt lat="35.1" lon="139.1"/><trkpt lat="35.2" lon="139.2"/></trkseg></trk></gpx>
        """, as: "gpx")
        XCTAssertEqual(gpx.map(\.latitude), [35.1, 35.2])
        let kml = try parse("""
        <kml><Point><coordinates>10,10</coordinates></Point><LineString><coordinates>139.1,35.1 139.2,35.2</coordinates></LineString></kml>
        """, as: "kml")
        XCTAssertEqual(kml.map(\.latitude), [35.1, 35.2])
        let json = try parse("""
        {"type":"FeatureCollection","features":[{"geometry":{"type":"Point","coordinates":[10,10]}},{"geometry":{"type":"LineString","coordinates":[[139.1,35.1],[139.2,35.2]]}}]}
        """, as: "geojson")
        XCTAssertEqual(json.map(\.latitude), [35.1, 35.2])
    }

    func testPlacesAloneStillMakeARoute() throws {
        let points = try parse("<gpx><wpt lat=\"35.1\" lon=\"139.1\"/><wpt lat=\"35.2\" lon=\"139.2\"/></gpx>", as: "gpx")
        XCTAssertEqual(points.map(\.latitude), [35.1, 35.2])
    }

    func testFileWithoutCoordinatesFails() {
        XCTAssertThrowsError(try parse("nothing here", as: "txt"))
        XCTAssertThrowsError(try parse("", as: "gpx"))
    }
}

final class SmallThingsTests: XCTestCase {
    func testTypedCoordinates() {
        XCTAssertEqual(PlaceSearch.coordinate(in: "35.6812, 139.7671")?.latitude, 35.6812)
        XCTAssertEqual(PlaceSearch.coordinate(in: "-33.8 151.2")?.longitude, 151.2)
        XCTAssertNil(PlaceSearch.coordinate(in: "Tokyo"))
        XCTAssertNil(PlaceSearch.coordinate(in: "135.6, 139.7"))
        XCTAssertNil(PlaceSearch.coordinate(in: "1, 2, 3"))
    }

    func testCodeIsSplitInTwo() {
        XCTAssertEqual(PairingCode.spaced("482915"), "482 915")
        XCTAssertEqual(PairingCode.spaced("12"), "12")
    }

    /// Used to take half a million steps and freeze the screen.
    func testLineBetweenContinentsStaysSmall() {
        let far = [CLLocationCoordinate2D(latitude: 35.68, longitude: 139.77), CLLocationCoordinate2D(latitude: 48.86, longitude: 2.35)]
        let player = RoutePlayer(route: far, pace: MovementMode.drive.pace)
        XCTAssertLessThan(player.points.count, 25_000)
        XCTAssertGreaterThan(player.length, 9_000_000)
    }

    @MainActor
    func testPinSavedBeforeItsNameIsKnownGetsItLater() {
        let spot = CLLocationCoordinate2D(latitude: 12.345678, longitude: 98.765432)
        let saved = SavedItems.shared
        saved.toggle(Place(name: Place.unnamed, area: "", coordinate: spot))
        saved.rename(Place(name: "Old Market", area: "Town", coordinate: spot))
        XCTAssertEqual(saved.places.first?.name, "Old Market")
        XCTAssertEqual(saved.places.first?.area, "Town")
        // A name that is already there stays.
        saved.rename(Place(name: "Something else", area: "", coordinate: spot))
        XCTAssertEqual(saved.places.first?.name, "Old Market")
        saved.toggle(Place(name: "", area: "", coordinate: spot))
        XCTAssertFalse(saved.contains(Place(name: "", area: "", coordinate: spot)))
    }

    func testSameRouteIsRecognised() throws {
        let path = [CLLocationCoordinate2D(latitude: 1.123456789, longitude: 2), CLLocationCoordinate2D(latitude: 1.1, longitude: 2)]
        let route = SavedRoute(name: "To work", mode: .bus, path: path, expectedTime: nil)
        let copy = try JSONDecoder().decode(SavedRoute.self, from: JSONEncoder().encode(route))
        XCTAssertTrue(copy.follows(path))
        XCTAssertFalse(copy.follows(path.reversed()))
        XCTAssertFalse(copy.follows([path[0]]))
    }

    func testSavedRouteSurvivesStorage() throws {
        let path = [CLLocationCoordinate2D(latitude: 1, longitude: 2), CLLocationCoordinate2D(latitude: 1.1, longitude: 2)]
        let route = SavedRoute(name: "To work", mode: .bus, path: path, expectedTime: 60)
        let copy = try JSONDecoder().decode(SavedRoute.self, from: JSONEncoder().encode(route))
        XCTAssertEqual(copy.id, route.id)
        XCTAssertEqual(copy.mode, .bus)
        XCTAssertEqual(copy.path.map(\.latitude), [1, 1.1])
        XCTAssertGreaterThan(copy.distance, 11_000)
    }
}
