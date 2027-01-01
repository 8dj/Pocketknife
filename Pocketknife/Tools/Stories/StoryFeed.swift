import Foundation

struct StoryOwner: Identifiable, Equatable {
    let id: String
    let name: String
    let picture: URL?
    /// Instagram hasn't heard yet that these were watched.
    let isNew: Bool
}

struct Story: Identifiable, Equatable {
    let id: String
    let media: MediaChoice
    let date: Date
    /// How long it stays on screen.
    let seconds: Double
}

/// What Instagram's own site gets when it shows stories.
enum StoryFeed {
    static func owners(_ answer: Loose) -> [StoryOwner] {
        answer["tray"].list.compactMap { entry in
            guard let id = entry["user"]["pk"].id ?? entry["user"]["id"].id, let name = entry["user"]["username"].text else { return nil }
            let newest = entry["latest_reel_media"].number ?? 0, seen = entry["seen"].number ?? 0
            return StoryOwner(id: id, name: name, picture: entry["user"]["profile_pic_url"].url, isNew: newest > seen)
        }
    }

    static func stories(_ answer: Loose, of owner: String) -> [Story] {
        let entry = answer["reels"][owner].exists ? answer["reels"][owner] : answer["reels_media"][0]
        return entry["items"].list.compactMap { item in
            guard let id = item["id"].id ?? item["pk"].id, let media = InstagramMedia.piece(item) else { return nil }
            let length = item["video_duration"].number ?? 0
            return Story(id: id, media: media, date: Date(timeIntervalSince1970: item["taken_at"].number ?? 0), seconds: media.kind == .video && length > 0 ? length : 5)
        }
        .sorted { $0.date < $1.date }
    }
}
