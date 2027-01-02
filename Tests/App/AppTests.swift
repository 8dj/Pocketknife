import ActivityKit
import MapKit
import Network
import SwiftUI
import XCTest
@testable import Pocketknife

/// Runs inside the app, for things that can't be seen from outside.
@MainActor
final class MapAnimationTests: XCTestCase {
    /// Opening and closing the map has to pass through the sizes in between.
    func testArrowAnimatesTheMap() async throws {
        describeButtons()
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: ToolsView(openSettings: {}))
        window.windowLevel = .alert
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        try await Task.sleep(for: .seconds(3))

        for (label, next) in [("Hide map", "Show map"), ("Show map", "Hide map")] {
            let arrow = try XCTUnwrap(element(label, in: window), "No \(label) button, only \(labels(in: window))")
            let start = bottomOfCard(in: window)
            XCTAssertTrue(arrow.accessibilityActivate())

            var edges: [Int] = []
            let clock = ContinuousClock()
            let end = clock.now + .seconds(2)
            while clock.now < end {
                edges.append(bottomOfCard(in: window))
                try await Task.sleep(for: .milliseconds(8))
            }
            let final = bottomOfCard(in: window)
            let between = Set(edges).filter { $0 > min(start, final) + 4 && $0 < max(start, final) - 4 }
            print("ANIMATION \(label): from \(start) to \(final), \(edges.count) looks, in between: \(between.sorted())")
            XCTAssertGreaterThan(abs(final - start), 200, "The card didn’t change size")
            XCTAssertFalse(between.isEmpty, "\(label) jumped straight to the end")
            XCTAssertNotNil(element(next, in: window))
        }
    }

    /// iOS glides markers most of the time and sometimes hops. Either way they have to arrive.
    func testMarkersReachTheirNextSpot() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        let walker = Walker()
        window.rootViewController = UIHostingController(rootView: WalkerMap(walker: walker))
        window.windowLevel = .alert
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        try await Task.sleep(for: .seconds(4))

        func position() throws -> CGFloat {
            let marker = try XCTUnwrap(views(in: window).first { $0 is MKAnnotationView }, "No marker")
            let layer = marker.layer.presentation() ?? marker.layer
            return layer.convert(CGPoint(x: layer.bounds.midX, y: 0), to: window.layer.presentation() ?? window.layer).x
        }
        let clock = ContinuousClock()
        for hop in 1...5 {
            let start = try position()
            withAnimation(.linear(duration: 1)) { walker.spot.longitude += 0.0006 }
            var seen = Set<Int>()
            let end = clock.now + .seconds(1)
            while clock.now < end {
                seen.insert(Int(try position()))
                try await Task.sleep(for: .milliseconds(20))
            }
            try await Task.sleep(for: .milliseconds(200))
            let final = try position()
            print("ANIMATION hop \(hop): from \(Int(start)) to \(Int(final)) through \(seen.sorted())")
            XCTAssertGreaterThan(final - start, 15, "The marker didn’t move")
        }
    }

    private func views(in view: UIView) -> [UIView] { [view] + view.subviews.flatMap(views) }

    /// Looks up the middle of the screen from below for the first thing that isn't background.
    private func bottomOfCard(in window: UIWindow) -> Int {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
        }
        guard let picture = image.cgImage else { return -1 }
        let width = picture.width, height = picture.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let context = CGContext(
            data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
        context?.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
        func pixel(_ row: Int) -> [Int] { (0..<3).map { Int(pixels[(row * width + width / 2) * 4 + $0]) } }
        let background = pixel(8)
        func isPage(_ row: Int) -> Bool { zip(pixel(row), background).allSatisfy { abs($0 - $1) <= 6 } }
        guard let top = (8..<height).first(where: { !isPage($0) }) else { return 0 }
        // The card ends where the page behind it shows for a while.
        return (top..<height - 8).first { row in (row..<row + 8).allSatisfy(isPage) } ?? height
    }

    /// SwiftUI only describes its buttons while VoiceOver or a test is asking. There is no public way
    /// to ask from inside the app.
    private func describeButtons() {
        let root = ProcessInfo.processInfo.environment["IPHONE_SIMULATOR_ROOT"] ?? ""
        guard let library = dlopen(root + "/usr/lib/libAccessibility.dylib", RTLD_NOW),
              let symbol = dlsym(library, "_AXSSetAutomationEnabled") else { return XCTFail("No accessibility library") }
        typealias Switch = @convention(c) (Int32) -> Void
        unsafeBitCast(symbol, to: Switch.self)(1)
    }

    private func element(_ label: String, in root: NSObject) -> NSObject? {
        allElements(in: root).first { $0.accessibilityLabel == label }
    }

    private func labels(in root: NSObject) -> [String] { allElements(in: root).compactMap(\.accessibilityLabel) }

    private func allElements(in root: NSObject) -> [NSObject] {
        var seen = Set<ObjectIdentifier>()
        var found: [NSObject] = []
        func search(_ object: NSObject) {
            guard seen.insert(ObjectIdentifier(object)).inserted else { return }
            if object.accessibilityLabel != nil { found.append(object) }
            var children = (object.accessibilityElements ?? []).compactMap { $0 as? NSObject }
            let count = object.accessibilityElementCount()
            if children.isEmpty, count != NSNotFound, count > 0, count < 1_000 {
                children = (0..<count).compactMap { object.accessibilityElement(at: $0) as? NSObject }
            }
            if let view = object as? UIView { children += view.subviews }
            children.forEach(search)
        }
        search(root)
        return found
    }
}

@MainActor
private final class Walker: ObservableObject {
    @Published var spot = CLLocationCoordinate2D(latitude: 35.6595, longitude: 139.7005)
}

private struct WalkerMap: View {
    @ObservedObject var walker: Walker

    var body: some View {
        Map(initialPosition: .camera(MapCamera(
            centerCoordinate: CLLocationCoordinate2D(latitude: 35.6595, longitude: 139.7005), distance: 3_000
        ))) {
            Annotation("", coordinate: walker.spot) { LocationDot(color: .blue) }
        }
    }
}

@MainActor
final class ToolTests: XCTestCase {
    func testEveryToolHasItsSymbol() {
        for tool in Tool.allCases { XCTAssertNotNil(UIImage(systemName: tool.symbol), "\(tool.title): \(tool.symbol)") }
    }

    func testEveryToolIsInOneGroup() {
        XCTAssertEqual(Tool.Group.allCases.flatMap(\.tools).count, Tool.allCases.count)
    }

    func testSystemLoad() async throws {
        let before = try XCTUnwrap(SystemLoad.ticks())
        try await Task.sleep(for: .seconds(1))
        let after = try XCTUnwrap(SystemLoad.ticks())
        let percent = try XCTUnwrap(after.percent(since: before))
        XCTAssertTrue((0...100).contains(percent), "\(percent)")
        XCTAssertNil(before.percent(since: after), "Time doesn’t run backwards")
        XCTAssertGreaterThan(try XCTUnwrap(SystemLoad.memoryUsed()), 100_000_000)
    }

    func testAppStoreArtwork() {
        let answer = #"{"resultCount":1,"results":[{"artworkUrl512":"https://is1-ssl.mzstatic.com/image/thumb/a/b/AppIcon.png/512x512bb.jpg"}]}"#
        XCTAssertEqual(
            AppStoreArtwork.artworkAddress(in: Data(answer.utf8))?.absoluteString,
            "https://is1-ssl.mzstatic.com/image/thumb/a/b/AppIcon.png/1024x1024bb.png"
        )
        XCTAssertNil(AppStoreArtwork.artworkAddress(in: Data(#"{"resultCount":0,"results":[]}"#.utf8)))
        XCTAssertNil(AppStoreArtwork.artworkAddress(in: Data("sorry".utf8)))
    }
}

/// These use the internet, like the tools do.
final class NetworkTests: XCTestCase {
    func testTheProfileIsServedAsAProfile() async throws {
        let profile = try BlockProfile.ads.data()
        let server = ProfileServer(profile: profile)
        let address = try await server.start()
        defer { server.stop() }
        for _ in 0..<2 {
            let (data, response) = try await URLSession.shared.data(from: address)
            XCTAssertEqual(data, profile)
            XCTAssertEqual((response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Type"), "application/x-apple-aspen-config")
        }
    }

    func testLookups() async throws {
        let apple = await Lookup.addresses(of: "www.apple.com")
        try XCTSkipIf(apple == nil, "No internet here")
        XCTAssertFalse(apple!.isEmpty)
        let nowhere = await Lookup.addresses(of: "does-not-exist.pocketknife.invalid")
        XCTAssertNil(nowhere)
        var ads: [[String]?] = []
        for host in BlockProfile.adHosts { ads.append(await Lookup.addresses(of: host)) }
        print("NETWORK ad hosts that exist: \(zip(BlockProfile.adHosts, ads).filter { $0.1 != nil }.map(\.0))")
        XCTAssertEqual(BlockProfile.isBlocking(ordinary: apple, ads: ads), false, "Nothing blocks ads on the build machines")
        var trackers = 0
        for host in Trackers.hosts where await Lookup.addresses(of: host) != nil { trackers += 1 }
        print("NETWORK trackers that exist: \(trackers) of \(Trackers.hosts.count)")
        XCTAssertGreaterThan(trackers, Trackers.hosts.count / 2)
    }

    func testSpeed() async throws {
        let reachable = await Lookup.addresses(of: "speed.cloudflare.com")
        try XCTSkipIf(reachable == nil, "No internet here")
        var steps: [SpeedTest.Step] = []
        let result = try await SpeedTest().run { step, _ in if steps.last != step { steps.append(step) } }
        print("NETWORK speed: \(result)")
        XCTAssertEqual(steps, [.ping, .download, .upload])
        XCTAssertGreaterThan(try XCTUnwrap(result.ping), 0)
        XCTAssertGreaterThan(try XCTUnwrap(result.download), 1)
        XCTAssertGreaterThan(try XCTUnwrap(result.upload), 1)
    }

    /// With a made-up printer on this machine.
    func testDevicesOnTheWifi() async throws {
        let printer = try NWListener(using: .tcp)
        printer.service = .init(name: "Test printer", type: "_ipp._tcp")
        printer.newConnectionHandler = { $0.start(queue: .main) }
        printer.start(queue: .main)
        defer { printer.cancel() }
        // Another address than the real one, because a device doesn't find itself.
        let wifi = try XCTUnwrap(Subnet(address: "10.99.0.2", mask: "255.255.255.252"))
        var found: [NetworkDevice] = []
        for await devices in NetworkScanner.devices(on: wifi) { found = devices }
        print("NETWORK devices: \(found.map { "\($0.name), \($0.address), \($0.kind)" })")
        XCTAssertEqual(found.first?.address, "10.99.0.2")
        XCTAssertEqual(found.first?.kind, .thisPhone)
        XCTAssertEqual(found.first { $0.name == "Test printer" }?.kind, .printer)
    }

    /// The ad blocker's own little website.
    func testTheProfileIsHandedOver() async throws {
        let profile = try BlockProfile.ads.data(), server = ProfileServer(profile: profile)
        let address = try await server.start()
        defer { server.stop() }
        for _ in 0..<2 {
            let (data, answer) = try await URLSession.shared.data(from: address)
            XCTAssertEqual(data, profile)
            XCTAssertEqual(answer.mimeType, "application/x-apple-aspen-config")
        }
    }
}

final class VPNTests: XCTestCase {
    func testNoticesThatTheVPNIsOff() {
        XCTAssertFalse(DeviceInfo.isVPNOn)
    }

    /// Runs on its own, after Tests/Tools/fake-vpn.py has set up the same kind of tunnel.
    func testNoticesThatTheVPNIsOn() {
        XCTAssertTrue(DeviceInfo.isVPNOn)
    }
}

/// The build runs these twice: with the part that draws the Dynamic Island, and after removing it like some
/// signing apps do. ISLAND_PART says which.
@MainActor
final class IslandPartTests: XCTestCase {
    func testKnowsWhetherThePartIsThere() {
        let isThere = Bundle.main.bundleURL.appending(path: "PlugIns/PocketknifeActivity.appex")
        XCTAssertEqual(LiveActivities.isPartInstalled, FileManager.default.fileExists(atPath: isThere.path))
        XCTAssertFalse(LiveActivities.hasWidgetPart(in: nil))
        XCTAssertFalse(LiveActivities.hasWidgetPart(in: URL.temporaryDirectory), "A folder without parts")
    }

    /// The reason for checking at all: iOS doesn't refuse, and then has nothing to show.
    func testIOSStartsActivitiesWithoutTheirPart() async throws {
        try XCTSkipIf(LiveActivities.isPartInstalled, "Only says something without the part")
        XCTAssertTrue(ActivityAuthorizationInfo().areActivitiesEnabled)
        let activity = try Activity.request(
            attributes: PairingActivityAttributes(), content: .init(state: .init(code: "482915"), staleDate: nil)
        )
        print("ISLAND iOS started an activity without its part, state: \(activity.activityState)")
        XCTAssertEqual(activity.activityState, .active)
        await activity.end(nil, dismissalPolicy: .immediate)
    }

    func testLeftoversAreTakenDown() async throws {
        _ = try Activity.request(attributes: PairingActivityAttributes(), content: .init(state: .init(code: "111111"), staleDate: nil))
        XCTAssertFalse(Activity<PairingActivityAttributes>.activities.isEmpty)
        await LiveActivities.endLeftovers()
        try await Task.sleep(for: .seconds(1))
        XCTAssertTrue(Activity<PairingActivityAttributes>.activities.allSatisfy { $0.activityState != .active })
    }
}

final class TemporaryFileTests: XCTestCase {
    func testLeftoverFilesAreRemovedAtLaunch() async throws {
        let files = FileManager.default, place = URL.temporaryDirectory
        let old = place.appending(path: UUID().uuidString, directoryHint: .isDirectory), other = place.appending(path: "Not ours \(UUID().uuidString)")
        try files.createDirectory(at: old, withIntermediateDirectories: true)
        try Data("video".utf8).write(to: old.appending(path: "holiday.mov"))
        try Data("system".utf8).write(to: other)
        defer { try? files.removeItem(at: other) }
        await TemporaryFiles.removeLeftovers().value
        XCTAssertFalse(files.fileExists(atPath: old.path))
        XCTAssertTrue(files.fileExists(atPath: other.path), "It may belong to iOS")
    }
}
