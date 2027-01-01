import Foundation

/// What iOS wrote down about apps in its App Privacy Report: when they used something, and whom they contacted.
struct PrivacyReport: Codable, Equatable {
    struct Use: Codable, Equatable {
        var count: Int
        var last: Date
    }

    struct Contact: Codable, Equatable, Identifiable {
        let domain: String
        var hits: Int
        var id: String { domain }
    }

    /// By app, and then by what it was: "location", "camera" and so on.
    private(set) var uses: [String: [String: Use]] = [:]
    private(set) var contacts: [String: [Contact]] = [:]
    private(set) var start = Date.distantFuture
    private(set) var end = Date.distantPast

    enum Failure: LocalizedError {
        case notAReport

        var errorDescription: String? { "This isn’t an App Privacy Report. Share it from Settings, save it to Files, and choose it here." }
    }

    /// One line for each thing that happened. Lines this doesn't know are skipped.
    init(_ data: Data) throws {
        var hits: [String: [String: Int]] = [:]
        for line in data.split(separator: UInt8(ascii: "\n")) {
            guard let entry = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any], let time = Self.date(entry["timeStamp"]) else { continue }
            switch entry["type"] as? String {
            case "access":
                // Every use has a beginning and an end, and only the beginning counts.
                guard let who = entry["accessor"] as? [String: Any], let app = who["identifier"] as? String, let what = entry["category"] as? String,
                      entry["kind"] as? String != "intervalEnd" else { continue }
                let before = uses[app]?[what]
                uses[app, default: [:]][what] = Use(count: (before?.count ?? 0) + 1, last: max(before?.last ?? time, time))
            case "networkActivity":
                guard let app = entry["bundleID"] as? String, let domain = entry["domain"] as? String else { continue }
                hits[app, default: [:]][domain.lowercased(), default: 0] += entry["hits"] as? Int ?? 1
            default: continue
            }
            (start, end) = (min(start, time), max(end, time))
        }
        guard !uses.isEmpty || !hits.isEmpty else { throw Failure.notAReport }
        contacts = hits.mapValues { $0.map { Contact(domain: $0.key, hits: $0.value) }.sorted { ($0.hits, $1.domain) > ($1.hits, $0.domain) } }
    }

    private static func date(_ value: Any?) -> Date? {
        guard let text = value as? String else { return nil }
        return precise.date(from: text) ?? plain.date(from: text)
    }

    private static let plain = ISO8601DateFormatter()
    private static let precise: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    func use(of permission: Permission, by app: String) -> Use? { permission.reportName.flatMap { uses[app]?[$0] } }

    func trackers(of app: String) -> [Contact] { (contacts[app] ?? []).filter { Trackers.isTracker($0.domain) } }
}

extension Permission {
    /// The report only knows about these.
    var reportName: String? {
        switch self {
        case .location, .camera, .microphone, .photos, .contacts: return rawValue
        case .media: return "mediaLibrary"
        default: return nil
        }
    }
}
