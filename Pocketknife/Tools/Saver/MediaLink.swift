import Foundation

/// The sites that need their own way. Everything else is treated like any page.
enum MediaSite: String, Codable {
    case tiktok = "TikTok", instagram = "Instagram", youtube = "YouTube", web = "Web"
}

/// A link somebody pasted, and what it leads to.
struct MediaLink: Equatable {
    let url: URL
    let site: MediaSite

    /// Shared texts often have words around the link.
    init?(in text: String) {
        let words = text.split(whereSeparator: \.isWhitespace).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "<>()[]\"'“”,")) }
        let found = words.first { $0.lowercased().hasPrefix("http://") || $0.lowercased().hasPrefix("https://") }
            ?? words.first { $0.contains(".") && $0.contains("/") && !$0.contains("@") }.map { "https://\($0)" }
        guard let found, let url = URL(string: found), let host = url.host?.lowercased(), host.contains("."), url.user == nil else { return nil }
        self.url = url.secure
        site = Self.site(of: host)
    }

    private static func site(of host: String) -> MediaSite {
        func belongs(to domain: String) -> Bool { host == domain || host.hasSuffix(".\(domain)") }
        if belongs(to: "tiktok.com") { return .tiktok }
        if belongs(to: "instagram.com") || belongs(to: "instagr.am") { return .instagram }
        if belongs(to: "youtube.com") || belongs(to: "youtu.be") || belongs(to: "youtube-nocookie.com") { return .youtube }
        return .web
    }

    private var path: [String] { url.path.split(separator: "/").map(String.init) }

    /// The eleven letters every YouTube video has.
    var youtubeID: String? {
        guard site == .youtube else { return nil }
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "v" }?.value
        let inPath = url.host?.hasSuffix("youtu.be") == true ? path.first : path.count > 1 && ["shorts", "embed", "live", "v"].contains(path[0]) ? path[1] : nil
        guard let id = query ?? inPath, id.count == 11, id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }) else { return nil }
        return id
    }

    /// The number behind "instagram.com/reel/Cxyz…". The letters are that number, written with 64 digits.
    var instagramPost: UInt64? {
        guard site == .instagram, let kind = path.firstIndex(where: { ["p", "reel", "reels", "tv"].contains($0) }), kind + 1 < path.count else { return nil }
        let digits = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")
        var number: UInt64 = 0
        for letter in path[kind + 1] {
            guard let digit = digits.firstIndex(of: letter), number <= UInt64.max >> 6 else { return nil }
            number = number << 6 | UInt64(digit)
        }
        return number > 0 ? number : nil
    }

    /// The name in "instagram.com/stories/name/…".
    var storyOwner: String? { site == .instagram && path.count > 1 && path[0] == "stories" && path[1] != "highlights" ? path[1] : nil }
}

extension URL {
    /// iOS doesn't load anything over plain "http", and nearly every site has both.
    var secure: URL {
        guard scheme?.lowercased() == "http", var parts = URLComponents(url: self, resolvingAgainstBaseURL: true) else { return self }
        parts.scheme = "https"
        return parts.url ?? self
    }
}
