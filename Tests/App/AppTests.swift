import SwiftUI
import XCTest
@testable import Pocketknife

/// Runs inside the app, for things that can't be seen from outside.
@MainActor
final class MapAnimationTests: XCTestCase {
    /// Opening and closing the map has to pass through the sizes in between.
    func testArrowAnimatesTheMap() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: ToolsView(openSettings: {}))
        window.windowLevel = .alert
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        try await Task.sleep(for: .seconds(3))

        for (label, next) in [("Hide map", "Show map"), ("Show map", "Hide map")] {
            let arrow = try XCTUnwrap(element(label, in: window), "No \(label) button")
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
        let background = pixel(height - 4)
        return (0..<height - 4).reversed().first { row in
            zip(pixel(row), background).contains { abs($0 - $1) > 6 }
        } ?? 0
    }

    private func element(_ label: String, in root: NSObject) -> NSObject? {
        var seen = Set<ObjectIdentifier>()
        func search(_ object: NSObject) -> NSObject? {
            guard seen.insert(ObjectIdentifier(object)).inserted else { return nil }
            if object.isAccessibilityElement, object.accessibilityLabel == label { return object }
            var children = (object.accessibilityElements ?? []).compactMap { $0 as? NSObject }
            let count = object.accessibilityElementCount()
            if children.isEmpty, count != NSNotFound, count > 0, count < 1_000 {
                children = (0..<count).compactMap { object.accessibilityElement(at: $0) as? NSObject }
            }
            if let view = object as? UIView { children += view.subviews }
            for child in children {
                if let found = search(child) { return found }
            }
            return nil
        }
        return search(root)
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
