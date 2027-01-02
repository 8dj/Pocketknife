import AVFoundation
import UniformTypeIdentifiers

/// Brings files to this iPhone and turns them into something Photos accepts.
enum MediaDownload {
    /// Returns one finished file. `progress` goes from 0 to 1.
    static func get(_ choice: MediaChoice, from found: FoundMedia, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let all = Double(choice.size ?? 0), mainPart = all > 0 ? Double(choice.main.size ?? 0) / all : 0.9
        let main = try await file(choice.main, kind: choice.kind, for: found) { progress(choice.sound == nil ? $0 : $0 * mainPart) }
        guard let sound = choice.sound else { return main }
        let audio = try await file(sound, kind: .sound, for: found) { progress(mainPart + $0 * (1 - mainPart) * 0.95) }
        defer { for part in [main, audio] { try? FileManager.default.removeItem(at: part.deletingLastPathComponent()) } }
        return try await join(main, audio, name: name(for: found, kind: .video, fallback: "mp4"))
    }

    // MARK: - One file

    private static func file(_ source: MediaSource, kind: MediaChoice.Kind, for found: FoundMedia, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        var request = URLRequest(url: source.url, timeoutInterval: 60)
        request.setValue(found.agent ?? PageBrowser.desktop, forHTTPHeaderField: "User-Agent")
        if let page = found.page { request.setValue(page.absoluteString, forHTTPHeaderField: "Referer") }
        if found.site == .tiktok, let cookies = await PageBrowser.cookies(for: source.url) { request.setValue(cookies, forHTTPHeaderField: "Cookie") }

        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            // YouTube slows whole files down to a crawl, but not pieces of them.
            if found.site == .youtube, let size = source.size { return try await pieces(of: request, size: size, in: folder, name: name(for: found, kind: kind, fallback: kind == .sound ? "m4a" : "mp4"), progress: progress) }
            let (temporary, answer) = try await download(request, size: source.size, progress: progress)
            let type = answer.mimeType.flatMap { UTType(mimeType: $0) } ?? UTType(filenameExtension: source.url.pathExtension)
            // An error page isn't a video, even if the server says that all is well.
            if type?.conforms(to: .html) == true || type?.conforms(to: .json) == true { throw SaverError.failed((answer as? HTTPURLResponse)?.statusCode ?? 0) }
            let fallback = kind == .video ? "mp4" : kind == .sound ? "m4a" : "jpg"
            let file = folder.appending(path: name(for: found, kind: kind, fallback: type?.preferredFilenameExtension ?? fallback))
            try FileManager.default.moveItem(at: temporary, to: file)
            return file
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    private static func download(_ request: URLRequest, size: Int64?, progress: @escaping @Sendable (Double) -> Void) async throws -> (URL, URLResponse) {
        let watcher = Watcher(size: size, progress: progress)
        let (file, answer) = try await URLSession.shared.download(for: request, delegate: watcher)
        if let code = (answer as? HTTPURLResponse)?.statusCode, !(200...299).contains(code) {
            try? FileManager.default.removeItem(at: file)
            throw SaverError.failed(code)
        }
        // iOS takes it back as soon as this function ends.
        let kept = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.moveItem(at: file, to: kept)
        return (kept, answer)
    }

    private static func pieces(of request: URLRequest, size: Int64, in folder: URL, name: String, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let file = folder.appending(path: name), length: Int64 = 10 << 20
        try Data().write(to: file)
        let output = try FileHandle(forWritingTo: file)
        defer { try? output.close() }
        for start in stride(from: Int64(0), to: size, by: Int64.Stride(length)) {
            try Task.checkCancellation()
            var request = request
            request.setValue("bytes=\(start)-\(min(start + length, size) - 1)", forHTTPHeaderField: "Range")
            let (data, answer) = try await URLSession.shared.data(for: request)
            guard let code = (answer as? HTTPURLResponse)?.statusCode, code == 206 || code == 200 && start == 0 else { throw SaverError.failed((answer as? HTTPURLResponse)?.statusCode ?? 0) }
            try output.write(contentsOf: data)
            progress(Double(start + Int64(data.count)) / Double(size))
            if code == 200 { break }
        }
        return file
    }

    private final class Watcher: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        private let size: Int64?
        private let progress: @Sendable (Double) -> Void
        private var watch: NSKeyValueObservation?

        init(size: Int64?, progress: @escaping @Sendable (Double) -> Void) {
            self.size = size
            self.progress = progress
        }

        func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
            watch = task.progress.observe(\.fractionCompleted) { [progress] done, _ in progress(done.fractionCompleted) }
        }
    }

    // MARK: - Picture and sound

    /// Puts them next to each other without changing either, so nothing gets worse and it is quick.
    static func join(_ video: URL, _ audio: URL, name: String) async throws -> URL {
        let picture = AVURLAsset(url: video), sound = AVURLAsset(url: audio)
        guard let pictureTrack = try await picture.loadTracks(withMediaType: .video).first, let soundTrack = try await sound.loadTracks(withMediaType: .audio).first else { throw SaverError.nothingFound }
        let both = AVMutableComposition(), length = try await picture.load(.duration), soundLength = try await sound.load(.duration)
        let first = both.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
        let second = both.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
        try first?.insertTimeRange(CMTimeRange(start: .zero, duration: length), of: pictureTrack, at: .zero)
        try second?.insertTimeRange(CMTimeRange(start: .zero, duration: min(length, soundLength)), of: soundTrack, at: .zero)
        first?.preferredTransform = try await pictureTrack.load(.preferredTransform)

        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: name)
        guard let export = AVAssetExportSession(asset: both, presetName: AVAssetExportPresetPassthrough) else { throw SaverError.nothingFound }
        export.outputURL = file
        export.outputFileType = .mp4
        export.shouldOptimizeForNetworkUse = true
        await export.export()
        if let error = export.error { throw error }
        return file
    }

    /// The title, without what files can't be called.
    static func name(for found: FoundMedia, kind: MediaChoice.Kind, fallback: String) -> String {
        let bad = CharacterSet(charactersIn: "/\\:?%*|\"<>").union(.newlines).union(.controlCharacters)
        var title = found.title.components(separatedBy: bad).joined(separator: " ").split(separator: " ").joined(separator: " ").prefix(60)
        // File names may have 255 bytes, and some emoji take more than twenty of them.
        while title.utf8.count > 200 { title.removeLast() }
        let clean = title.trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        return "\(clean.isEmpty ? "Download" : clean).\(fallback)"
    }
}
