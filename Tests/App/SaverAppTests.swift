import AVFoundation
import XCTest
@testable import Pocketknife

final class SaverAppTests: XCTestCase {
    private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)

    override func setUpWithError() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    func testNames() {
        func name(_ title: String) -> String { MediaDownload.name(for: FoundMedia(site: .web, title: title, pieces: []), kind: .video, fallback: "mp4") }
        XCTAssertEqual(name("A/B: \"C\"?\nD"), "A B C D.mp4")
        XCTAssertEqual(name("../../etc"), "etc.mp4")
        XCTAssertEqual(name("..."), "Download.mp4")
        XCTAssertEqual(name(String(repeating: "x", count: 200)).count, 64)
        XCTAssertLessThan(name(String(repeating: "🤷🏽‍♀️", count: 60)).utf8.count, 255, "No file can be called that")
    }

    func testThePicturesAndSoundGoTogether() async throws {
        let video = try await film(seconds: 2), sound = try tone(seconds: 3)
        let both = try await MediaDownload.join(video, sound, name: "Both.mp4")
        let asset = AVURLAsset(url: both), length = try await asset.load(.duration).seconds
        XCTAssertEqual(length, 2, accuracy: 0.2, "The sound goes on after the picture ends")
        let pictures = try await asset.loadTracks(withMediaType: .video), sounds = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(pictures.count, 1)
        XCTAssertEqual(sounds.count, 1)
        let size = try await pictures[0].load(.naturalSize)
        XCTAssertEqual(size, CGSize(width: 64, height: 64))
        try? FileManager.default.removeItem(at: both.deletingLastPathComponent())
    }

    func testTheShelfKeepsTheNewest() throws {
        let shelf = SavedMediaShelf(folder: folder.appending(path: "Shelf"), limit: 2)
        var list: [SavedMedia] = []
        for number in 1...3 {
            let file = folder.appending(path: "\(number).mp4")
            try Data(count: number * 10).write(to: file)
            list = try shelf.add(file, title: "Video \(number)", detail: "Web", isSound: false)
        }
        XCTAssertEqual(list.map(\.title), ["Video 3", "Video 2"])
        XCTAssertEqual(shelf.all(), list)
        XCTAssertEqual(list[0].size, 30)
        XCTAssertTrue(FileManager.default.fileExists(atPath: shelf.url(of: list[0]).path))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.appending(path: "Shelf").path).count, 3, "The file of the oldest is still there")
        XCTAssertEqual(shelf.delete(list[0]).map(\.title), ["Video 2"])
    }

    /// Real sites, which change and may not like the build machine. So this reports, and only insists on the plain ones.
    func testLive() async throws {
        for (name, link, mustWork) in [
            ("a file", "https://interactive-examples.mdn.mozilla.net/media/cc0-videos/flower.mp4", true),
            ("a page", "https://www.w3schools.com/html/html5_video.asp", true),
            ("YouTube", "https://www.youtube.com/watch?v=jNQXAC9IVRw", false),
            ("TikTok", "https://www.tiktok.com/@patroxofficial/video/6742501081818877190", false)
        ] {
            do {
                let found = try await MediaFinder.find(XCTUnwrap(MediaLink(in: link)))
                print("SAVER \(name): \(found.title) by \(found.author ?? "-"), \(found.pieces[0].map(\.title))")
                let file = try await MediaDownload.get(found.pieces[0][0], from: found) { _ in }
                let asset = AVURLAsset(url: file), length = try await asset.load(.duration).seconds, size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                let tracks = try await asset.load(.tracks).map(\.mediaType.rawValue)
                print("SAVER \(name): \(file.lastPathComponent), \(size) bytes, \(length) seconds, \(tracks)")
                XCTAssertGreaterThan(length, 1, name)
            } catch {
                print("SAVER \(name) failed: \(error) \(error.localizedDescription)")
                if mustWork && !(error is URLError) { XCTFail("\(name): \(error)") }
            }
        }
    }

    // MARK: - Making files

    private func film(seconds: Int) async throws -> URL {
        let url = folder.appending(path: "film.mp4")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 64, AVVideoHeightKey: 64])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        writer.add(input)
        XCTAssertTrue(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        for frame in 0...seconds * 10 {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(10)) }
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(nil, 64, 64, kCVPixelFormatType_32BGRA, nil, &buffer)
            XCTAssertTrue(adaptor.append(try XCTUnwrap(buffer), withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 10)))
        }
        input.markAsFinished()
        await writer.finishWriting()
        XCTAssertEqual(writer.status, .completed)
        return url
    }

    private func tone(seconds: Double) throws -> URL {
        let url = folder.appending(path: "tone.m4a")
        let file = try AVAudioFile(forWriting: url, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1])
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(seconds * 44_100)))
        buffer.frameLength = buffer.frameCapacity
        for frame in 0..<Int(buffer.frameLength) { buffer.floatChannelData?[0][frame] = Float(sin(Double(frame) * 440 * 2 * .pi / 44_100)) * 0.3 }
        try file.write(from: buffer)
        return url
    }
}

@MainActor
final class CardsTests: XCTestCase {
    func testCardsStay() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = CardsModel(folder: folder)
        func picture(_ width: CGFloat, _ height: CGFloat) throws -> Data {
            try XCTUnwrap(UIGraphicsImageRenderer(size: CGSize(width: width, height: height)).image { UIColor.purple.setFill(); $0.fill(CGRect(x: 0, y: 0, width: width, height: height)) }.pngData())
        }
        model.add(try picture(3_000, 1_500))
        model.add(try picture(300, 500))
        XCTAssertEqual(model.cards.map(\.isTall), [true, false], "The newest comes first")
        XCTAssertLessThanOrEqual(model.cards[1].picture.size.width, 2_000)
        XCTAssertEqual(model.cards[1].picture.size.width / model.cards[1].picture.size.height, 2, accuracy: 0.01)
        XCTAssertEqual(CardsModel(folder: folder).cards.map(\.id), model.cards.map(\.id))
        model.add(Data("no picture".utf8))
        XCTAssertNotNil(model.problem)
        model.show(model.cards[1])
        model.shown = nil
        model.showFavorite()
        XCTAssertEqual(model.shown, model.cards[1], "The last one that was shown is the one for the double tap")
        model.delete(model.cards[1])
        model.showFavorite()
        XCTAssertEqual(model.shown, model.cards[0])
        XCTAssertEqual(CardsModel(folder: folder).cards.count, 1)
    }
}
