import Foundation

/// The App Store keeps every icon at full size. The iPhone only has the small one it shows.
enum AppStoreArtwork {
    static func picture(of app: String, country: String = Locale.current.region?.identifier ?? "US") async -> Data? {
        // Some apps are only sold in some countries.
        for place in country == "US" ? ["US"] : [country, "US"] {
            guard let address = URL(string: "https://itunes.apple.com/lookup?bundleId=\(app)&country=\(place)&entity=software"),
                  let answer = try? await URLSession.shared.data(from: address).0,
                  let artwork = artworkAddress(in: answer),
                  let (picture, response) = try? await URLSession.shared.data(from: artwork),
                  (response as? HTTPURLResponse)?.statusCode == 200 else { continue }
            return picture
        }
        return nil
    }

    /// The answer links to a small picture. The same address with a bigger size gives the full one.
    static func artworkAddress(in answer: Data) -> URL? {
        struct Answer: Decodable {
            struct Result: Decodable { let artworkUrl512: String? }
            let results: [Result]
        }
        guard let link = (try? JSONDecoder().decode(Answer.self, from: answer))?.results.first?.artworkUrl512,
              let end = link.range(of: "/", options: .backwards) else { return nil }
        return URL(string: String(link[..<end.lowerBound]) + "/1024x1024bb.png")
    }
}
