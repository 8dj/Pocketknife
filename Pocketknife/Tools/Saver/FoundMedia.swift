import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A file on a site's servers.
struct MediaSource: Equatable {
    let url: URL
    var size: Int64?
}

/// One way to save something: a quality, or only its sound.
struct MediaChoice: Equatable, Identifiable {
    enum Kind: Equatable { case video, picture, sound }

    let title: String
    let kind: Kind
    let main: MediaSource
    /// For videos that come without it.
    var sound: MediaSource?

    var id: String { title + main.url.absoluteString }
    var size: Int64? { main.size.map { $0 + (sound?.size ?? 0) } }
}

/// What a link leads to.
struct FoundMedia: Equatable {
    var site: MediaSite
    var title: String
    var author: String?
    /// One for a video, more for an album. Each has its choices, the best one first.
    var pieces: [[MediaChoice]]
    /// Some servers only answer if the request says which page it is from.
    var page: URL?
    /// And some want to talk to the same app as before.
    var agent: String?
}

enum SaverError: LocalizedError, Equatable {
    case noLink
    case nothingFound
    case inPieces
    case live
    case needsLogin(String)
    case refused(String, String)
    case failed(Int)

    var errorDescription: String? {
        switch self {
        case .noLink: return "There is no link in that."
        case .nothingFound: return "There is no video or picture Pocketknife can find on this page."
        case .inPieces: return "This site only hands its video out in pieces. Pocketknife can’t put those together."
        case .live: return "This is live right now. Try again when it’s over."
        case .needsLogin(let site): return "\(site) only shows this to people who are logged in."
        case .refused(let site, let reason): return "\(site) says: \(reason)"
        case .failed(let code): return "The site didn’t hand it over (error \(code)). Sites change often, so this may need an update."
        }
    }
}

/// JSON from strangers, where anything can be missing.
struct Loose {
    private let value: Any?

    init(_ value: Any?) { self.value = value }
    init(_ data: Data) { value = try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed) }

    subscript(_ key: String) -> Loose { Loose((value as? [String: Any])?[key]) }
    subscript(_ index: Int) -> Loose { Loose((value as? [Any]).flatMap { $0.indices.contains(index) ? $0[index] : nil }) }

    var list: [Loose] { (value as? [Any] ?? []).map(Loose.init) }
    var fields: [String: Loose] { (value as? [String: Any] ?? [:]).mapValues(Loose.init) }
    var exists: Bool { value != nil && !(value is NSNull) }
    var text: String? { (value as? String).flatMap { $0.isEmpty ? nil : $0 } }
    var number: Double? { (value as? NSNumber)?.doubleValue ?? (value as? String).flatMap(Double.init) }
    var isTrue: Bool { (value as? Bool) ?? false }
    var id: String? { text ?? (value as? NSNumber)?.stringValue }

    var url: URL? {
        guard let text, let url = URL(string: text.hasPrefix("//") ? "https:\(text)" : text), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        return url.secure
    }
}

// MARK: - YouTube

enum YouTubeMedia {
    /// YouTube's own apps get plain links to its files. Each of these is asked until one has them.
    enum App: CaseIterable {
        case vision, producer

        private var fields: [String: Any] {
            switch self {
            case .vision:
                return ["clientName": "VISIONOS", "clientVersion": "1.02", "deviceMake": "Apple", "deviceModel": "RealityDevice17,1", "osName": "visionOS", "osVersion": "26.5.23O471"]
            case .producer:
                return ["clientName": "IOS_PRODUCER", "clientVersion": "0.147.945", "deviceMake": "Apple", "deviceModel": "iPhone16,2", "osName": "iPhone", "osVersion": "18.3.2.22D82"]
            }
        }

        private var number: Int { self == .vision ? 101 : 92 }

        var agent: String {
            self == .vision
                ? "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"
                : "com.google.ios.youtubeproducer/0.147.945 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)"
        }

        func question(about video: String) -> URLRequest {
            var request = URLRequest(url: URL(string: "https://www.youtube.com/youtubei/v1/player?prettyPrint=false")!)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue(agent, forHTTPHeaderField: "User-Agent")
            request.setValue("\(number)", forHTTPHeaderField: "X-YouTube-Client-Name")
            request.setValue(fields["clientVersion"] as? String, forHTTPHeaderField: "X-YouTube-Client-Version")
            request.setValue("https://www.youtube.com", forHTTPHeaderField: "Origin")
            let client = fields.merging(["userAgent": agent, "hl": "en", "timeZone": "UTC", "utcOffsetMinutes": 0]) { first, _ in first }
            request.httpBody = try? JSONSerialization.data(withJSONObject: [
                "context": ["client": client], "videoId": video, "contentCheckOk": true, "racyCheckOk": true,
                "playbackContext": ["contentPlaybackContext": ["html5Preference": "HTML5_PREF_WANTS"]]
            ] as [String: Any])
            return request
        }
    }

    static func read(_ answer: Loose) throws -> FoundMedia {
        let state = answer["playabilityStatus"], details = answer["videoDetails"]
        if details["isLive"].isTrue { throw SaverError.live }
        if let status = state["status"].text, status != "OK" {
            let reason = state["reason"].text ?? state["messages"][0].text ?? "This video isn’t available."
            // It asks some networks for a login to keep programs out. Its own words say that better.
            throw status == "LOGIN_REQUIRED" && !reason.contains("bot") ? SaverError.needsLogin("YouTube") : SaverError.refused("YouTube", reason)
        }
        let formats = answer["streamingData"]["adaptiveFormats"].list + answer["streamingData"]["formats"].list
        func source(_ format: Loose) -> MediaSource? { format["url"].url.map { MediaSource(url: $0, size: format["contentLength"].number.map { Int64($0) }) } }
        func codecs(_ format: Loose) -> String { format["mimeType"].text ?? "" }

        // Sound that iPhones play, in the language of the video and without a leveled copy.
        let sounds = formats.filter { codecs($0).hasPrefix("audio/mp4") && codecs($0).contains("mp4a") && source($0) != nil && !$0["isDrc"].isTrue }
            .filter { !$0["audioTrack"].exists || $0["audioTrack"]["audioIsDefault"].isTrue }
        let sound = sounds.max { ($0["bitrate"].number ?? 0) < ($1["bitrate"].number ?? 0) }.flatMap(source)

        var best: [Int: (bitrate: Double, choice: MediaChoice)] = [:]
        for format in formats where codecs(format).hasPrefix("video/mp4") && codecs(format).contains("avc1") {
            guard let main = source(format), let height = format["height"].number.map({ Int($0) }) else { continue }
            let hasSound = codecs(format).contains("mp4a"), bitrate = format["bitrate"].number ?? 0
            guard hasSound || sound != nil, bitrate > best[height]?.bitrate ?? -1 else { continue }
            let title = format["qualityLabel"].text ?? "\(height)p"
            best[height] = (bitrate, MediaChoice(title: title, kind: .video, main: main, sound: hasSound ? nil : sound))
        }
        var choices = best.sorted { $0.key > $1.key }.map(\.value.choice)
        if let sound { choices.append(MediaChoice(title: "Audio only", kind: .sound, main: sound)) }
        guard !choices.isEmpty else { throw SaverError.nothingFound }
        return FoundMedia(site: .youtube, title: details["title"].text ?? "YouTube video", author: details["author"].text, pieces: [choices])
    }
}

// MARK: - TikTok

enum TikTokMedia {
    /// The data that every TikTok page carries for its own player.
    static func read(_ data: Loose, page: URL) throws -> FoundMedia {
        let detail = data["__DEFAULT_SCOPE__"]["webapp.video-detail"], post = detail["itemInfo"]["itemStruct"]
        guard post.exists else {
            if let code = detail["statusCode"].number, code != 0 { throw SaverError.refused("TikTok", detail["statusMsg"].text ?? "This video isn’t available.") }
            throw SaverError.nothingFound
        }
        let name = post["author"]["uniqueId"].text, title = post["desc"].text ?? name.map { "TikTok by @\($0)" } ?? "TikTok"
        var found = FoundMedia(site: .tiktok, title: title, author: name.map { "@\($0)" }, pieces: [], page: page)
        let pictures = post["imagePost"]["images"].list.compactMap { $0["imageURL"]["urlList"].list.lazy.compactMap(\.url).first }
        if !pictures.isEmpty {
            found.pieces = pictures.map { [MediaChoice(title: "Picture", kind: .picture, main: MediaSource(url: $0))] }
            return found
        }
        // The one that plays has no watermark. TikTok's own newer codec doesn't play anywhere else.
        let video = post["video"]
        var choices: [(Double, MediaChoice)] = video["bitrateInfo"].list.compactMap { entry in
            guard entry["CodecType"].text.map({ $0.contains("h264") || $0.contains("avc") }) ?? true, let url = entry["PlayAddr"]["UrlList"].list.lazy.compactMap(\.url).first else { return nil }
            let width = entry["PlayAddr"]["Width"].number, height = entry["PlayAddr"]["Height"].number, short = min(width ?? 0, height ?? 0)
            return (entry["Bitrate"].number ?? 0, MediaChoice(title: short > 0 ? "\(Int(short))p" : "Video", kind: .video, main: MediaSource(url: url, size: entry["PlayAddr"]["DataSize"].number.map { Int64($0) })))
        }
        choices.sort { $0.0 > $1.0 }
        if choices.isEmpty, let url = video["playAddr"].url ?? video["playAddr"][0]["src"].url ?? video["downloadAddr"].url {
            choices = [(0, MediaChoice(title: "Video", kind: .video, main: MediaSource(url: url)))]
        }
        guard let best = choices.first?.1 else { throw SaverError.nothingFound }
        found.pieces = [[best]]
        return found
    }
}

// MARK: - Instagram

enum InstagramMedia {
    /// One picture or video, the way Instagram's own site gets it.
    static func piece(_ item: Loose) -> MediaChoice? {
        func largest(_ list: [Loose]) -> Loose? { list.filter { $0["url"].url != nil }.max { ($0["width"].number ?? 0) * ($0["height"].number ?? 0) < ($1["width"].number ?? 0) * ($1["height"].number ?? 0) } }
        if let video = largest(item["video_versions"].list), let url = video["url"].url { return MediaChoice(title: "Video", kind: .video, main: MediaSource(url: url)) }
        return largest(item["image_versions2"]["candidates"].list)?["url"].url.map { MediaChoice(title: "Picture", kind: .picture, main: MediaSource(url: $0)) }
    }

    static func read(_ answer: Loose) throws -> FoundMedia {
        let post = answer["items"][0]
        guard post.exists else { throw SaverError.nothingFound }
        let album = post["carousel_media"].list, pieces = (album.isEmpty ? [post] : album).compactMap(piece).map { [$0] }
        guard !pieces.isEmpty else { throw SaverError.nothingFound }
        let name = post["user"]["username"].text
        let caption = post["caption"]["text"].text?.split(separator: "\n").first.map(String.init)
        return FoundMedia(site: .instagram, title: caption ?? name.map { "Post by @\($0)" } ?? "Instagram post", author: name.map { "@\($0)" }, pieces: pieces, page: URL(string: "https://www.instagram.com/"))
    }
}

// MARK: - Any page

enum WebPageMedia {
    /// Looks at what pages say about themselves for link previews, and then at their players.
    /// `playing` is what the players on the page have loaded.
    static func read(_ html: String, page: URL, playing: [String] = []) throws -> FoundMedia {
        let tags = metaTags(in: html)
        let title = tags["og:title"] ?? tags["twitter:title"] ?? element("title", in: html) ?? page.host ?? "Video"
        var found = FoundMedia(site: .web, title: title, author: tags["og:site_name"] ?? page.host, pieces: [], page: page)
        let isPlayerPage = tags["og:video:type"]?.contains("html") == true
        let preview = isPlayerPage ? [] : ["og:video:secure_url", "og:video:url", "og:video", "twitter:player:stream"].compactMap { tags[$0] }
        let candidates = preview + playing + attributes("contentUrl", in: html, pattern: #""contentUrl"\s*:\s*"([^"]+)""#)
            + attributes("src", in: html, pattern: #"<(?:video|source)\b[^>]*?\bsrc\s*=\s*["']([^"']+)["']"#)
        let links = candidates.compactMap { link(decode($0.replacingOccurrences(of: "\\/", with: "/")), on: page) }
        if let video = links.first(where: { !isPlaylist($0) }) {
            let isSound = ["mp3", "m4a", "aac", "wav", "ogg", "flac"].contains(video.pathExtension.lowercased())
            found.pieces = [[MediaChoice(title: isSound ? "Audio" : "Video", kind: isSound ? .sound : .video, main: MediaSource(url: video))]]
            return found
        }
        if !links.isEmpty || playing.contains(where: { $0.hasPrefix("blob:") }) { throw SaverError.inPieces }
        guard let picture = (tags["og:image:secure_url"] ?? tags["og:image"] ?? tags["twitter:image"]).flatMap({ link($0, on: page) }) else { throw SaverError.nothingFound }
        found.pieces = [[MediaChoice(title: "Picture", kind: .picture, main: MediaSource(url: picture))]]
        return found
    }

    private static func isPlaylist(_ url: URL) -> Bool { ["m3u8", "mpd"].contains(url.pathExtension.lowercased()) }

    private static func link(_ text: String, on page: URL) -> URL? {
        guard let url = URL(string: text, relativeTo: page)?.absoluteURL, ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        return url.secure
    }

    static func metaTags(in html: String) -> [String: String] {
        var tags: [String: String] = [:]
        for tag in matches(#"<meta\b[^>]*>"#, in: html, group: 0) {
            guard let name = matches(#"\b(?:property|name)\s*=\s*["']([^"']+)["']"#, in: tag).first?.lowercased() else { continue }
            guard let value = matches(#"\bcontent\s*=\s*"([^"]*)""#, in: tag).first ?? matches(#"\bcontent\s*=\s*'([^']*)'"#, in: tag).first else { continue }
            if tags[name] == nil, !value.isEmpty { tags[name] = decode(value) }
        }
        return tags
    }

    private static func element(_ name: String, in html: String) -> String? {
        matches("<\(name)[^>]*>([^<]*)</\(name)>", in: html).first.map { decode($0).trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 }
    }

    private static func attributes(_ name: String, in html: String, pattern: String) -> [String] { matches(pattern, in: html) }

    private static func matches(_ pattern: String, in text: String, group: Int = 1) -> [String] {
        guard let expression = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return [] }
        return expression.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { Range($0.range(at: group), in: text).map { String(text[$0]) } }
    }

    /// "&amp;" and its relatives.
    static func decode(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var result = "", rest = text[...]
        while let start = rest.firstIndex(of: "&") {
            result += rest[..<start]
            rest = rest[start...]
            guard let end = rest.prefix(12).firstIndex(of: ";"), case let name = rest[rest.index(after: start)..<end], !name.contains("&") else {
                result += "&"
                rest = rest.dropFirst()
                continue
            }
            let known: [Substring: String] = ["amp": "&", "quot": "\"", "apos": "'", "lt": "<", "gt": ">", "nbsp": " "]
            let number = name.hasPrefix("#x") || name.hasPrefix("#X") ? UInt32(name.dropFirst(2), radix: 16) : name.hasPrefix("#") ? UInt32(name.dropFirst()) : nil
            if let text = known[name] ?? number.flatMap(Unicode.Scalar.init).map({ String(Character($0)) }) { result += text } else { result += rest[...end] }
            rest = rest[rest.index(after: end)...]
        }
        return result + rest
    }
}
