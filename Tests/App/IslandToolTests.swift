import ActivityKit
import UIKit
import XCTest
@testable import Pocketknife

final class IslandToolTests: XCTestCase {
    func testTheStepsComeInOrder() {
        let settings = IslandKind.delivery.standard, start = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertEqual(settings.stops.count, 2)
        func status(_ part: Double) -> String { settings.content(for: .delivery, start: start, length: 1000, at: start.addingTimeInterval(part * 1000)).status }
        XCTAssertEqual(status(0), "Preparing your order")
        XCTAssertEqual(status(0.424), "Preparing your order")
        XCTAssertEqual(status(0.425), "On the way")
        XCTAssertEqual(status(0.85), "Almost there")
        XCTAssertEqual(status(0.999), "Almost there")
        XCTAssertEqual(status(1), "Enjoy your meal")
        XCTAssertEqual(status(50), "Enjoy your meal")

        let content = settings.content(for: .delivery, start: start, length: 1000, at: start)
        XCTAssertEqual(content.lastStatus, "Enjoy your meal")
        XCTAssertEqual(content.parts.count, 3)
        XCTAssertEqual(content.parts.first?.lowerBound, start)
        XCTAssertEqual(content.parts.last?.upperBound, content.end)
        for (one, next) in zip(content.parts, content.parts.dropFirst()) { XCTAssertEqual(one.upperBound, next.lowerBound) }
    }

    func testEveryKindMakesSense() {
        for kind in IslandKind.allCases {
            let content = kind.standard.content(for: kind, start: .now, at: .now)
            XCTAssertFalse(content.title.isEmpty, kind.rawValue)
            XCTAssertNotNil(UIImage(systemName: content.symbol), "\(kind): iOS has no symbol \(content.symbol)")
            for symbol in kind.symbols { XCTAssertNotNil(UIImage(systemName: symbol), "\(kind): iOS has no symbol \(symbol)") }
            XCTAssertEqual(content.layout == .journey, !content.status.isEmpty, kind.rawValue)
            XCTAssertGreaterThan(content.end, .now.addingTimeInterval(-1))
        }
        for tool in Tool.allCases { XCTAssertNotNil(UIImage(systemName: tool.symbol), "\(tool) has no picture") }
    }

    @MainActor
    func testADayThatIsOverIsNotCountedDownTo() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "countdown-test"))
        defer { defaults.removePersistentDomain(forName: "countdown-test") }
        let model = IslandModel(defaults: defaults), tomorrow = Date.now.addingTimeInterval(86_400)
        model[.countdown].name = "Graduation"
        model[.countdown].date = tomorrow
        XCTAssertEqual(model[.countdown].date, tomorrow)
        model[.countdown].date = .now.addingTimeInterval(-3 * 86_400)
        XCTAssertGreaterThan(model[.countdown].date, .now)
        XCTAssertEqual(model[.countdown].name, "Graduation", "Only the date starts over")
    }

    func testTheLongestTextsAndAPictureStillFit() throws {
        let long = String(repeating: "طلبك في الطريق 🛵 ", count: 20)
        var settings = IslandKind.delivery.standard
        settings.name = long
        settings.detail = long
        settings.steps = [long, long, long, long]
        settings.picture = TinyPicture.make(from: try XCTUnwrap(noisyPicture().pngData()))
        XCTAssertNotNil(settings.picture, "No picture was small enough")
        let size = try JSONEncoder().encode(settings.content(for: .delivery, start: .now, at: .now)).count
        print("ISLAND biggest content: \(size) bytes")
        XCTAssertLessThan(size, 3900, "iOS takes 4 KB, and the kind has to fit too")
        XCTAssertNil(TinyPicture.make(from: Data("no picture".utf8)))
    }

    func testPicturesAreCutToASquare() throws {
        let wide = UIGraphicsImageRenderer(size: CGSize(width: 600, height: 200)).image { context in
            UIColor.red.setFill(); context.fill(CGRect(x: 0, y: 0, width: 600, height: 200))
            UIColor.blue.setFill(); context.fill(CGRect(x: 200, y: 0, width: 200, height: 200))
        }
        let small = try XCTUnwrap(TinyPicture.make(from: XCTUnwrap(wide.pngData())).flatMap(UIImage.init))
        XCTAssertEqual(small.size.width, small.size.height)
        let corner = try XCTUnwrap(small.cgImage?.cropping(to: CGRect(x: 2, y: 2, width: 1, height: 1))), pixel = color(of: corner)
        XCTAssertGreaterThan(pixel[2], 200, "The middle of the picture is blue: \(pixel)")
        XCTAssertLessThan(pixel[0], 60)
    }

    /// When the app was closed for a while, the words have to catch up as soon as it is back.
    @MainActor
    func testADeliveryCatchesUpAfterARestart() async throws {
        try XCTSkipUnless(LiveActivities.isPartInstalled)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "island-restart-test"))
        defer { defaults.removePersistentDomain(forName: "island-restart-test") }
        let begun = Date.now.addingTimeInterval(-600), settings = IslandKind.delivery.standard
        let old = settings.content(for: .delivery, start: begun, length: 1_000, at: begun)
        XCTAssertEqual(old.status, "Preparing your order")
        let activity = try Activity.request(attributes: IslandAttributes(kind: "delivery"), content: .init(state: old, staleDate: old.end))
        let model = IslandModel(defaults: defaults)
        XCTAssertEqual(model.running, [.delivery])
        var status: String?
        for _ in 0..<50 where status != "On the way" {
            status = Activity<IslandAttributes>.activities.first { $0.id == activity.id }?.content.state.status
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertEqual(status, "On the way", "It still says what was true ten minutes ago")
        await model.stop(.delivery)
    }

    @MainActor
    func testADeliveryGoesAllTheWay() async throws {
        try XCTSkipUnless(LiveActivities.isPartInstalled)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "island-test"))
        defer { defaults.removePersistentDomain(forName: "island-test") }
        let model = IslandModel(defaults: defaults)
        model[.delivery].name = "Corner Bakery"
        XCTAssertEqual(IslandModel(defaults: defaults)[.delivery].name, "Corner Bakery", "It wasn’t kept")

        await model.start(.delivery, length: 20)
        XCTAssertNil(model.problem)
        XCTAssertEqual(model.running, [.delivery])
        // Looked up every time, because one that was fetched before may keep what it had then.
        func shown() -> IslandContent? { Activity<IslandAttributes>.activities.first { $0.attributes.kind == "delivery" && $0.activityState != .dismissed }?.content.state }
        XCTAssertEqual(shown()?.title, "Corner Bakery")
        var seen: [String] = []
        let start = Date.now
        for _ in 0..<260 where seen.last != "Enjoy your meal" {
            if let status = shown()?.status, seen.last != status {
                seen.append(status)
                print("ISLAND \(status) after \(Date.now.timeIntervalSince(start).formatted(.number.precision(.fractionLength(1)))) s")
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertEqual(seen, ["Preparing your order", "On the way", "Almost there", "Enjoy your meal"])

        // A second one of the same kind takes the place of the first.
        await model.start(.delivery, length: 60)
        try await Task.sleep(for: .seconds(1))
        XCTAssertEqual(Activity<IslandAttributes>.activities.filter { $0.activityState == .active }.count, 1)
        // A restarted app finds it again.
        XCTAssertEqual(IslandModel(defaults: defaults).running, [.delivery])
        await model.stop(.delivery)
        try await Task.sleep(for: .seconds(1))
        XCTAssertEqual(model.running, [])
        XCTAssertFalse(Activity<IslandAttributes>.activities.contains { $0.activityState == .active })
        XCTAssertFalse(BackgroundAudioManager.shared.isRunning, "The app stays awake for nothing")
    }

    // MARK: - Helpers

    /// Noise is the hardest thing there is to make small.
    private func noisyPicture() -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 512, height: 512)).image { context in
            for y in stride(from: 0, to: 512, by: 4) {
                for x in stride(from: 0, to: 512, by: 4) {
                    UIColor(red: .random(in: 0...1), green: .random(in: 0...1), blue: .random(in: 0...1), alpha: 1).setFill()
                    context.fill(CGRect(x: x, y: y, width: 4, height: 4))
                }
            }
        }
    }

    private func color(of image: CGImage) -> [UInt8] {
        var pixel = [UInt8](repeating: 0, count: 4)
        CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?
            .draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return pixel
    }
}
