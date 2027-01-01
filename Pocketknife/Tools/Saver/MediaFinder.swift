import Foundation
import UniformTypeIdentifiers

/// Finds out what is behind a link.
enum MediaFinder {
    @MainActor
    static func find(_ link: MediaLink) async throws -> FoundMedia {
        switch link.site {
        case .youtube: return try await youtube(link)
        case .tiktok: return try await tiktok(link)
        case .instagram: return try await instagram(link)
        case .web: return try await page(link)
        }
    }

    private static func youtube(_ link: MediaLink) async throws -> FoundMedia {
        guard let id = link.youtubeID else { throw SaverError.nothingFound }
        var problem: Error = SaverError.nothingFound
        for app in YouTubeMedia.App.allCases {
            do {
                let (data, answer) = try await URLSession.shared.data(for: app.question(about: id))
                guard let code = (answer as? HTTPURLResponse)?.statusCode, code == 200 else { throw SaverError.failed((answer as? HTTPURLResponse)?.statusCode ?? 0) }
                var found = try YouTubeMedia.read(Loose(data))
                found.agent = app.agent
                return found
            } catch SaverError.live { throw SaverError.live } catch { problem = error }
        }
        throw problem
    }

    @MainActor
    private static func tiktok(_ link: MediaLink) async throws -> FoundMedia {
        let browser = PageBrowser()
        defer { browser.close() }
        browser.open(link.url)
        let data = try await browser.wait(seconds: 25) { _ in await browser.text("document.getElementById('__UNIVERSAL_DATA_FOR_REHYDRATION__')?.textContent ?? null") }
        guard let data else { throw SaverError.nothingFound }
        return try TikTokMedia.read(Loose(Data(data.utf8)), page: browser.address ?? link.url)
    }

    @MainActor
    private static func instagram(_ link: MediaLink) async throws -> FoundMedia {
        guard let post = link.instagramPost else { throw link.storyOwner == nil ? SaverError.nothingFound : SaverError.refused("Pocketknife", "Stories have their own page here. Open Stories below.") }
        return try InstagramMedia.read(try await InstagramSession.shared.ask("/api/v1/media/\(post)/info/"))
    }

    @MainActor
    private static func page(_ link: MediaLink) async throws -> FoundMedia {
        var request = URLRequest(url: link.url, timeoutInterval: 20)
        request.setValue(PageBrowser.desktop, forHTTPHeaderField: "User-Agent")
        // Only the beginning says what it is, so a big file isn't loaded twice.
        let (bytes, answer) = try await URLSession.shared.bytes(for: request)
        let kind = answer.mimeType.flatMap { UTType(mimeType: $0) }
        if let kind, let choice = direct(kind, answer) {
            bytes.task.cancel()
            return FoundMedia(site: .web, title: ((answer.suggestedFilename ?? link.url.lastPathComponent) as NSString).deletingPathExtension, author: link.url.host(), pieces: [[choice]], page: nil)
        }
        var html = Data()
        for try await byte in bytes {
            html.append(byte)
            if html.count > 4_000_000 { break }
        }
        let page = answer.url ?? link.url
        do { return try WebPageMedia.read(String(decoding: html, as: UTF8.self), page: page) } catch { return try await rendered(page) }
    }

    private static func direct(_ kind: UTType, _ answer: URLResponse) -> MediaChoice? {
        guard let url = answer.url else { return nil }
        let source = MediaSource(url: url, size: answer.expectedContentLength > 0 ? answer.expectedContentLength : nil)
        if kind.conforms(to: .movie) { return MediaChoice(title: "Video", kind: .video, main: source) }
        if kind.conforms(to: .image) { return MediaChoice(title: "Picture", kind: .picture, main: source) }
        if kind.conforms(to: .audio) { return MediaChoice(title: "Audio", kind: .sound, main: source) }
        return nil
    }

    /// Some pages are empty until their scripts have run.
    @MainActor
    private static func rendered(_ page: URL) async throws -> FoundMedia {
        let browser = PageBrowser()
        defer { browser.close() }
        browser.open(page)
        var problem: Error = SaverError.nothingFound
        let found = try await browser.wait(seconds: 12) { _ -> FoundMedia? in
            let players = try? await browser.run("return [...document.querySelectorAll('video, audio, source')].map(x => x.currentSrc || x.src).filter(x => x)") as? [String]
            guard let html = await browser.text("document.documentElement.outerHTML") else { return nil }
            do {
                let media = try WebPageMedia.read(html, page: browser.address ?? page, playing: players ?? [])
                // A preview picture is there from the start. A video may still be coming.
                if media.pieces[0][0].kind == .picture { problem = Preview(media: media); return nil }
                return media
            } catch { if !(problem is Preview) { problem = error }; return nil }
        }
        if let found { return found }
        if let preview = problem as? Preview { return preview.media }
        throw problem
    }

    private struct Preview: Error { let media: FoundMedia }
}
