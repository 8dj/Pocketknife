import Foundation
import FoundationNetworking
import XCTest

/// Reads answers in the form the sites send them, with made-up contents.
final class SaverTests: XCTestCase {
    func testLinks() throws {
        func site(_ text: String) -> MediaSite? { MediaLink(in: text)?.site }
        XCTAssertEqual(MediaLink(in: "Check out this video! https://vm.tiktok.com/ZM12345/ #fyp")?.url.absoluteString, "https://vm.tiktok.com/ZM12345/")
        XCTAssertEqual(site("https://www.tiktok.com/@someone/video/7300000000000000000"), .tiktok)
        XCTAssertEqual(site("youtu.be/jNQXAC9IVRw"), .youtube)
        XCTAssertEqual(site("(https://example.com/a.mp4)"), .web)
        XCTAssertEqual(MediaLink(in: "HTTP://example.com:8080/a.mp4?x=1")?.url.absoluteString, "https://example.com:8080/a.mp4?x=1")
        XCTAssertEqual(site("https://tiktok.com.example.org/x"), .web, "Another site that only starts like TikTok")
        XCTAssertEqual(site("https://nottiktok.com/x"), .web)
        for text in ["", "hello", "someone@example.com/x", "http://", "https://localhost/x", "file:///etc/passwd", "https://user@instagram.com/p/x", "javascript:alert(1)"] {
            XCTAssertNil(MediaLink(in: text), text)
        }

        for text in ["https://www.youtube.com/watch?v=jNQXAC9IVRw&t=3", "https://youtu.be/jNQXAC9IVRw?si=abc", "https://m.youtube.com/shorts/jNQXAC9IVRw", "https://youtube.com/live/jNQXAC9IVRw"] {
            XCTAssertEqual(MediaLink(in: text)?.youtubeID, "jNQXAC9IVRw", text)
        }
        for text in ["https://www.youtube.com/@someone", "https://www.youtube.com/watch?v=short", "https://www.youtube.com/watch?v=jNQXAC9IV%22w", "https://example.com/watch?v=jNQXAC9IVRw"] {
            XCTAssertNil(MediaLink(in: text)?.youtubeID, text)
        }

        XCTAssertEqual(MediaLink(in: "https://www.instagram.com/p/BA/")?.instagramPost, 64)
        XCTAssertEqual(MediaLink(in: "https://www.instagram.com/someone/reel/CA_/?igsh=x")?.instagramPost, UInt64(2 * 64 * 64 + 63))
        XCTAssertEqual(MediaLink(in: "https://www.instagram.com/reel/DEabcdefghi/")?.instagramPost.map { $0 > 3_000_000_000_000_000_000 }, true)
        XCTAssertNil(MediaLink(in: "https://www.instagram.com/p/\(String(repeating: "z", count: 30))/")?.instagramPost, "Too long for a number")
        XCTAssertNil(MediaLink(in: "https://www.instagram.com/someone/")?.instagramPost)
        XCTAssertEqual(MediaLink(in: "https://www.instagram.com/stories/someone/123/")?.storyOwner, "someone")
    }

    func testYouTube() throws {
        func video(_ height: Int, _ bitrate: Int, _ codec: String = "avc1.640028", url: String? = nil, label: String? = nil) -> [String: Any] {
            ["url": url ?? "https://r1.googlevideo.com/v\(height)-\(bitrate)", "height": height, "bitrate": bitrate, "contentLength": "1000", "qualityLabel": label ?? "\(height)p", "mimeType": "video/mp4; codecs=\"\(codec)\""]
        }
        func sound(_ bitrate: Int, _ more: [String: Any] = [:], mime: String = "audio/mp4; codecs=\"mp4a.40.2\"") -> [String: Any] {
            ["url": "https://r1.googlevideo.com/a\(bitrate)", "bitrate": bitrate, "contentLength": "50", "mimeType": mime].merging(more) { $1 }
        }
        var noLink = video(2160, 9_000_000)
        noLink["url"] = nil
        noLink["signatureCipher"] = "s=abc"
        let answer: [String: Any] = [
            "playabilityStatus": ["status": "OK"], "videoDetails": ["title": "A day at the zoo", "author": "Someone"],
            "streamingData": [
                "adaptiveFormats": [
                    video(720, 1_000), video(1080, 3_000), video(1080, 5_000, label: "1080p60"), video(1440, 9_000, "av01.0.12M.08"), noLink,
                    sound(128), sound(300, ["isDrc": true]), sound(256, ["audioTrack": ["audioIsDefault": false]]), sound(999, mime: "audio/webm; codecs=\"opus\"")
                ],
                "formats": [video(360, 500, "avc1.42001E, mp4a.40.2")]
            ] as [String: Any]
        ]
        let found = try YouTubeMedia.read(Loose(answer))
        XCTAssertEqual(found.title, "A day at the zoo")
        XCTAssertEqual(found.pieces[0].map(\.title), ["1080p60", "720p", "360p", "Audio only"], "Only what an iPhone can play, the best first")
        XCTAssertEqual(found.pieces[0][0].main.url.lastPathComponent, "v1080-5000")
        XCTAssertEqual(found.pieces[0][0].sound?.url.lastPathComponent, "a128")
        XCTAssertEqual(found.pieces[0][0].size, 1_050)
        XCTAssertNil(found.pieces[0][2].sound, "That one has its sound already")

        func failure(_ answer: [String: Any]) -> SaverError? { do { _ = try YouTubeMedia.read(Loose(answer)); return nil } catch { return error as? SaverError } }
        XCTAssertEqual(failure(["playabilityStatus": ["status": "LOGIN_REQUIRED", "reason": "Sign in"]]), .needsLogin("YouTube"))
        XCTAssertEqual(failure(["playabilityStatus": ["status": "LOGIN_REQUIRED", "reason": "Sign in to confirm you’re not a bot"]]), .refused("YouTube", "Sign in to confirm you’re not a bot"))
        XCTAssertEqual(failure(["playabilityStatus": ["status": "ERROR", "reason": "Video unavailable"]]), .refused("YouTube", "Video unavailable"))
        XCTAssertEqual(failure(["playabilityStatus": ["status": "OK"], "videoDetails": ["isLive": true]]), .live)
        XCTAssertEqual(failure([:]), .nothingFound)
        XCTAssertEqual(failure(["playabilityStatus": ["status": "OK"], "streamingData": ["adaptiveFormats": [noLink]]]), .nothingFound)

        for app in YouTubeMedia.App.allCases {
            let request = app.question(about: "jNQXAC9IVRw"), body = Loose(request.httpBody ?? Data())
            XCTAssertEqual(body["videoId"].text, "jNQXAC9IVRw")
            XCTAssertEqual(body["context"]["client"]["userAgent"].text, request.value(forHTTPHeaderField: "User-Agent"))
        }
    }

    func testTikTok() throws {
        let page = try XCTUnwrap(URL(string: "https://www.tiktok.com/@someone/video/1"))
        func post(_ more: [String: Any]) -> Loose {
            Loose(["__DEFAULT_SCOPE__": ["webapp.video-detail": ["statusCode": 0, "itemInfo": ["itemStruct": ["desc": "Sunset", "author": ["uniqueId": "someone"]].merging(more) { $1 }]]]] as [String: Any])
        }
        func rate(_ bitrate: Int, _ codec: String, _ width: Int) -> [String: Any] {
            ["Bitrate": bitrate, "CodecType": codec, "PlayAddr": ["UrlList": ["https://v1.tiktokcdn.com/\(codec)\(bitrate)", "https://v2.tiktokcdn.com/x"], "DataSize": "700", "Width": width, "Height": width * 16 / 9]]
        }
        let found = try TikTokMedia.read(post(["video": ["bitrateInfo": [rate(500, "h264", 576), rate(9_000, "h265_hvc1", 1080), rate(2_000, "h264", 720)], "playAddr": "https://v3.tiktokcdn.com/play"]]), page: page)
        XCTAssertEqual(found.title, "Sunset")
        XCTAssertEqual(found.author, "@someone")
        XCTAssertEqual(found.pieces.map { $0.map(\.main.url.lastPathComponent) }, [["h2642000"]])
        XCTAssertEqual(found.pieces[0][0].title, "720p")
        XCTAssertEqual(found.pieces[0][0].size, 700)
        XCTAssertEqual(try TikTokMedia.read(post(["video": ["playAddr": "//v3.tiktokcdn.com/play"]]), page: page).pieces[0][0].main.url.absoluteString, "https://v3.tiktokcdn.com/play")

        let album = try TikTokMedia.read(post(["imagePost": ["images": [["imageURL": ["urlList": ["https://p1.tiktokcdn.com/1.jpeg"]]], ["imageURL": ["urlList": ["https://p1.tiktokcdn.com/2.jpeg"]]]]]]), page: page)
        XCTAssertEqual(album.pieces.count, 2)
        XCTAssertEqual(album.pieces[0][0].kind, .picture)

        XCTAssertThrowsError(try TikTokMedia.read(Loose(["__DEFAULT_SCOPE__": ["webapp.video-detail": ["statusCode": 10_204, "statusMsg": "item doesn't exist"]]]), page: page)) {
            XCTAssertEqual($0 as? SaverError, .refused("TikTok", "item doesn't exist"))
        }
        XCTAssertThrowsError(try TikTokMedia.read(Loose(nil), page: page)) { XCTAssertEqual($0 as? SaverError, .nothingFound) }
    }

    func testInstagram() throws {
        func picture(_ name: String) -> [String: Any] { ["image_versions2": ["candidates": [["url": "https://scontent.cdninstagram.com/small", "width": 320, "height": 320], ["url": "https://scontent.cdninstagram.com/\(name)", "width": 1440, "height": 1800]]]] }
        let video = picture("cover").merging(["video_versions": [["url": "https://scontent.cdninstagram.com/v.mp4", "width": 720, "height": 1280]]]) { $1 }
        let album = try InstagramMedia.read(Loose(["items": [["carousel_media": [picture("one"), video], "user": ["username": "someone"], "caption": ["text": "First line\nsecond"]] as [String: Any]]]))
        XCTAssertEqual(album.pieces.map { $0[0].main.url.lastPathComponent }, ["one", "v.mp4"])
        XCTAssertEqual(album.pieces.map { $0[0].kind }, [.picture, .video])
        XCTAssertEqual(album.title, "First line")
        XCTAssertEqual(try InstagramMedia.read(Loose(["items": [video]])).pieces.count, 1)
        XCTAssertThrowsError(try InstagramMedia.read(Loose(["message": "login_required", "status": "fail"])))
    }

    func testStories() {
        func owner(_ id: Any, _ name: String, newest: Int, seen: Int) -> [String: Any] { ["user": ["pk": id, "username": name, "profile_pic_url": "https://scontent.cdninstagram.com/p"], "latest_reel_media": newest, "seen": seen] }
        let owners = StoryFeed.owners(Loose(["tray": [owner(123, "liv.makes", newest: 20, seen: 0), owner("9", "the.trail", newest: 20, seen: 20), ["broken": true]]]))
        XCTAssertEqual(owners.map(\.id), ["123", "9"])
        XCTAssertEqual(owners.map(\.isNew), [true, false])
        let picture: [String: Any] = ["id": "2_123", "taken_at": 200, "image_versions2": ["candidates": [["url": "https://scontent.cdninstagram.com/2", "width": 1080, "height": 1920]]]]
        let video: [String: Any] = ["id": "1_123", "taken_at": 100, "video_duration": 12.5, "video_versions": [["url": "https://scontent.cdninstagram.com/1", "width": 720, "height": 1280]]]
        let stories = StoryFeed.stories(Loose(["reels": ["123": ["items": [picture, video]]]]), of: "123")
        XCTAssertEqual(stories.map(\.id), ["1_123", "2_123"], "The oldest comes first")
        XCTAssertEqual(stories.map(\.seconds), [12.5, 5])
        XCTAssertEqual(StoryFeed.stories(Loose(["reels_media": [["items": [video]]]]), of: "123").count, 1)
        XCTAssertEqual(StoryFeed.stories(Loose(nil), of: "123"), [])
    }

    func testPages() throws {
        let page = try XCTUnwrap(URL(string: "https://news.example.com/story/1"))
        func address(_ html: String, playing: [String] = []) throws -> String? { try WebPageMedia.read(html, page: page, playing: playing).pieces.first?.first?.main.url.absoluteString }
        let html = """
        <html><head><title>A &amp; B</title><META content='https://cdn.example.com/v.mp4?a=1&amp;b=2' property='og:video:secure_url'>
        <meta property="og:title" content="Cats &#39;n&#x27; dogs &quot;live&quot;"/><meta property="og:image" content="/cover.jpg"></head></html>
        """
        let found = try WebPageMedia.read(html, page: page)
        XCTAssertEqual(found.title, "Cats 'n' dogs \"live\"")
        XCTAssertEqual(found.pieces[0][0].main.url.absoluteString, "https://cdn.example.com/v.mp4?a=1&b=2")
        XCTAssertEqual(found.author, "news.example.com")

        XCTAssertEqual(try address("<video class=x\n src='../clip.mp4' controls>"), "https://news.example.com/clip.mp4")
        XCTAssertEqual(try address(#"<script type="application/ld+json">{"contentUrl": "https:\/\/cdn.example.com\/a.mp4"}</script>"#), "https://cdn.example.com/a.mp4")
        XCTAssertEqual(try address("<p>nothing</p>", playing: ["http://cdn.example.com/now.mp4"]), "https://cdn.example.com/now.mp4")
        XCTAssertEqual(try address(#"<meta property="og:image" content="/cover.jpg">"#), "https://news.example.com/cover.jpg", "A picture is better than nothing")
        XCTAssertEqual(try address(#"<meta property="og:video" content="https://example.com/player.html"><meta property="og:video:type" content="text/html"><source src="a.mp4">"#), "https://news.example.com/story/a.mp4", "A page with a player isn’t a video")
        XCTAssertThrowsError(try address("<video src='stream.m3u8'>")) { XCTAssertEqual($0 as? SaverError, .inPieces) }
        XCTAssertThrowsError(try address("<p></p>", playing: ["blob:https://x/1"])) { XCTAssertEqual($0 as? SaverError, .inPieces) }
        XCTAssertThrowsError(try address("<p>nothing</p>")) { XCTAssertEqual($0 as? SaverError, .nothingFound) }
        XCTAssertThrowsError(try address("<video src='javascript:alert(1)'>"))
        for (text, plain) in [("a & b", "a & b"), ("&&amp;&", "&&&"), ("&unknown; &#x110000; &#99999999999;", "&unknown; &#x110000; &#99999999999;"), ("", "")] { XCTAssertEqual(WebPageMedia.decode(text), plain) }
    }
}
