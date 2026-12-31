import CoreLocation
import MapKit

/// Search suggestions while typing. Also understands typed coordinates.
@MainActor
final class PlaceSearch: NSObject, ObservableObject, MKLocalSearchCompleterDelegate {
    struct Suggestion: Identifiable {
        let id = UUID()
        let title: String
        let subtitle: String
        fileprivate let source: Source

        fileprivate enum Source {
            case completion(MKLocalSearchCompletion)
            case coordinate(CLLocationCoordinate2D)
        }
    }

    @Published var text = "" {
        didSet { if text != oldValue { update() } }
    }
    @Published private(set) var suggestions: [Suggestion] = []

    private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]
    }

    func place(for suggestion: Suggestion) async -> Place? {
        switch suggestion.source {
        case .coordinate(let coordinate):
            return await PlaceNamer.place(at: coordinate)
        case .completion(let completion):
            guard let item = try? await MKLocalSearch(request: .init(completion: completion)).start().mapItems.first else { return nil }
            return Place(name: item.name ?? completion.title, area: completion.subtitle, coordinate: item.placemark.coordinate)
        }
    }

    private func update() {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        completer.cancel()
        if query.isEmpty {
            suggestions = []
        } else if let coordinate = Self.coordinate(in: query) {
            suggestions = [Suggestion(title: query, subtitle: "Coordinates", source: .coordinate(coordinate))]
        } else {
            completer.queryFragment = query
        }
    }

    /// Reads "35.6812, 139.7671". Latitude comes first, like in every maps app.
    nonisolated static func coordinate(in text: String) -> CLLocationCoordinate2D? {
        let parts = text.split(whereSeparator: { $0 == "," || $0.isWhitespace })
        guard parts.count == 2, let latitude = Double(parts[0]), let longitude = Double(parts[1]) else { return nil }
        let coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        return CLLocationCoordinate2DIsValid(coordinate) ? coordinate : nil
    }

    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        MainActor.assumeIsolated {
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            suggestions = completer.results.prefix(6).map {
                Suggestion(title: $0.title, subtitle: $0.subtitle, source: .completion($0))
            }
        }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {}
}

/// Turns a spot on the map into a name people recognise.
enum PlaceNamer {
    static func place(at coordinate: CLLocationCoordinate2D) async -> Place {
        var place = Place(name: "Dropped pin", area: "", coordinate: coordinate)
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        guard let mark = try? await CLGeocoder().reverseGeocodeLocation(location).first else { return place }
        let area = [mark.locality ?? mark.administrativeArea, mark.country].compactMap { $0 }
        place.name = mark.areasOfInterest?.first ?? mark.name ?? area.first ?? place.name
        place.area = area.filter { $0 != place.name }.joined(separator: ", ")
        return place
    }
}
