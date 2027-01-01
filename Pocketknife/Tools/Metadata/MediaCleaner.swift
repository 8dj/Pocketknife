import AVFoundation

/// Videos and recordings. Picture and sound are copied as they are.
enum MediaCleaner {
    static func details(of url: URL) async throws -> [HiddenDetail] {
        let asset = AVURLAsset(url: url)
        guard let items = try? await asset.load(.metadata), try await asset.load(.isReadable) else { throw CleaningError.unreadable }
        var found: [HiddenDetail] = []
        for item in items {
            guard let text = await text(of: item) else { continue }
            switch item.identifier {
            case .quickTimeMetadataLocationISO6709, .quickTimeUserDataLocationISO6709, .identifier3GPUserDataLocation:
                let place = coordinates(in: text)
                found.append(HiddenDetail(.place, "Place", text, latitude: place?.0, longitude: place?.1))
            case .quickTimeMetadataCreationDate, .quickTimeUserDataCreationDate, .commonIdentifierCreationDate, .id3MetadataRecordingTime, .iTunesMetadataReleaseDate:
                found += HiddenDetail(.date, "Recorded", optional: (try? Date(text, strategy: .iso8601))?.formatted(date: .abbreviated, time: .shortened) ?? text).map { [$0] } ?? []
            case .quickTimeMetadataModel, .quickTimeUserDataModel, .commonIdentifierModel:
                found += HiddenDetail(.device, "Camera", optional: text).map { [$0] } ?? []
            case .quickTimeMetadataSoftware, .quickTimeUserDataSoftware, .commonIdentifierSoftware, .iTunesMetadataEncodingTool:
                found += HiddenDetail(.software, "Software", optional: text).map { [$0] } ?? []
            case .commonIdentifierArtist, .commonIdentifierAuthor, .commonIdentifierCreator, .iTunesMetadataArtist, .id3MetadataLeadPerformer,
                 .quickTimeMetadataAuthor, .quickTimeMetadataArtist:
                found += HiddenDetail(.person, "Artist", optional: text).map { [$0] } ?? []
            case .commonIdentifierTitle, .iTunesMetadataSongName, .id3MetadataTitleDescription, .quickTimeMetadataTitle:
                found += HiddenDetail(.text, "Title", optional: text).map { [$0] } ?? []
            case .quickTimeMetadataMake, .quickTimeUserDataMake, .commonIdentifierMake:
                break // The model says the same.
            default:
                let name = item.identifier?.rawValue.split(separator: "/").last.map(String.init) ?? "Other"
                found += HiddenDetail(.identifier, name, optional: String(text.prefix(80))).map { [$0] } ?? []
            }
        }
        return Array(Set(found)).sorted { ($0.kind, $0.title) < ($1.kind, $1.title) }
    }

    /// Writes a copy with only the picture and the sound next to `url`.
    static func clean(_ url: URL, to destination: URL) async throws {
        let asset = AVURLAsset(url: url)
        let bare = AVMutableComposition()
        let length = CMTimeRange(start: .zero, duration: try await asset.load(.duration))
        // iPhone videos also carry tracks with notes, such as where faces are. Those stay behind.
        for track in try await asset.load(.tracks) where track.mediaType == .video || track.mediaType == .audio {
            guard let copy = bare.addMutableTrack(withMediaType: track.mediaType, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw CleaningError.unsupported }
            try copy.insertTimeRange(length, of: track, at: .zero)
            if track.mediaType == .video { copy.preferredTransform = try await track.load(.preferredTransform) }
        }
        guard let export = AVAssetExportSession(asset: bare, presetName: AVAssetExportPresetPassthrough) else { throw CleaningError.unsupported }
        let type: AVFileType = switch url.pathExtension.lowercased() {
        case "mp4": .mp4
        case "m4v": .m4v
        case "m4a": .m4a
        case "wav": .wav
        default: .mov
        }
        export.metadata = []
        export.outputURL = destination
        export.outputFileType = type
        await export.export()
        guard export.status == .completed else { throw export.error ?? CleaningError.incomplete }
        guard try await details(of: destination).isEmpty else { throw CleaningError.incomplete }
    }

    /// "+35.6595+139.7005+040.000/"
    static func coordinates(in text: String) -> (Double, Double)? {
        let parts = text.matches(of: #/[+-][0-9]+(?:\.[0-9]+)?/#).compactMap { Double($0.output) }
        return parts.count >= 2 ? (parts[0], parts[1]) : nil
    }

    private static func text(of item: AVMetadataItem) async -> String? {
        if let text = try? await item.load(.stringValue) { return text }
        return (try? await item.load(.dateValue))?.formatted(date: .abbreviated, time: .shortened)
    }
}
