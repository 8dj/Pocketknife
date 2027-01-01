import Foundation
import XCTest

final class HomeScreenTests: XCTestCase {
    private let phone = FakePhone.shared
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    override func setUp() { phone.behave("ok") }

    override func tearDown() {
        try? FileManager.default.removeItem(at: folder)
        for _ in 0..<60 where Tunnel.alive > 0 { Thread.sleep(forTimeInterval: 0.05) }
        XCTAssertEqual(Tunnel.alive, 0, "A tunnel stayed open")
    }

    func testSavingAndRestoring() throws {
        let tunnel = try Tunnel()
        let before = try HomeLayout.read(over: tunnel)
        XCTAssertEqual(before.pages, 1)
        XCTAssertEqual(before.apps, ["com.apple.mobilesafari", "com.example.kite", "com.example.dice"])
        XCTAssertEqual(HomeLayout.item(before.lists[1][1]), .folder(name: "Games", apps: ["com.example.dice"]))

        let store = SavedLayouts(folder: folder)
        let saved = try store.save(before, name: "Before the big sort", at: Date(timeIntervalSince1970: 1_000))
        let again = try XCTUnwrap(store.all().first)
        XCTAssertEqual(again.name, "Before the big sort")
        XCTAssertEqual(again.date, saved.date)
        XCTAssertEqual(again.layout.differences(to: before), 0)

        // Somebody puts everything somewhere else.
        let mess = try layout([["com.example.dice"], ["com.apple.mobilesafari"], ["com.example.kite"]])
        XCTAssertEqual(try mess.restore(installed: [], over: tunnel), 0)
        XCTAssertEqual(try HomeLayout.read(over: tunnel).differences(to: before), 3)
        XCTAssertEqual(try again.layout.restore(installed: [], over: tunnel), 0)
        XCTAssertEqual(try HomeLayout.read(over: tunnel).differences(to: before), 0, "It isn’t like before")

        try store.rename(again, to: "Work")
        XCTAssertEqual(store.all().map(\.name), ["Work"])
        try Data("damaged".utf8).write(to: folder.appendingPathComponent("\(UUID().uuidString).plist"))
        XCTAssertEqual(store.all().count, 1, "A damaged file hides the others")
        store.delete(again)
        XCTAssertEqual(store.all().count, 0)
    }

    func testNothingGetsLost() throws {
        let saved = try layout([["phone", "safari"], ["gone", "mail", ["Games": ["chess", "gone2"]], ["Empty": ["gone3"]]], ["gone"], ["notes"]])
        let now = try layout([["safari", "phone"], ["mail", "chess", "notes", "new", ["Work": ["new2"]]]])
        let wanted = saved.adapted(to: now, installed: ["phone", "safari", "mail", "chess", "notes", "new", "new2"])
        XCTAssertEqual(wanted.apps, now.apps, "Every app that is there now, and no other")
        XCTAssertEqual(wanted.pages, 3, "The empty page is gone, and the new apps have one of their own")
        XCTAssertEqual(wanted.lists[0].map(HomeLayout.item), [.app("phone"), .app("safari")])
        XCTAssertEqual(wanted.lists[1].map(HomeLayout.item), [.app("mail"), .folder(name: "Games", apps: ["chess"])])
        XCTAssertEqual(wanted.lists[3].map(HomeLayout.item), [.app("new"), .app("new2")])

        // Widgets and things nobody knows stay as they are, and so do apps that only the App Library shows.
        let special = try XCTUnwrap(HomeLayout([[], [["gridSize": "medium", "widgetIdentifier": "weather"], ["webClipURL": "https://example.com"], ["bundleIdentifier": "hidden"]]] as [[Any]]))
        let kept = special.adapted(to: now, installed: ["hidden"])
        XCTAssertEqual(kept.lists[1].map(HomeLayout.item), [.widget("medium"), .other, .app("hidden")])
        XCTAssertEqual(kept.lists[0].count, 0, "The dock stays first, even when it is empty")
        XCTAssertNil(HomeLayout("something else"))
    }

    private func layout(_ lists: [[Any]]) throws -> HomeLayout {
        func entry(_ value: Any) -> Any {
            if let folder = value as? [String: [String]], let name = folder.keys.first {
                return ["displayName": name, "listType": "folder", "iconLists": [folder[name]!.map { ["displayIdentifier": $0] }]] as [String: Any]
            }
            return ["displayIdentifier": value as! String]
        }
        return try XCTUnwrap(HomeLayout(lists.map { $0.map(entry) }))
    }

    func testThePrivacyReport() throws {
        let text = """
        {"_marker":"<metadata>","exportTimestamp":"2026-12-30T10:00:00.000+02:00"}
        {"accessor":{"identifier":"com.example.kite","identifierType":"bundleID"},"category":"location","identifier":"1","kind":"intervalBegin","timeStamp":"2026-12-29T09:00:00.000+02:00","type":"access"}
        {"accessor":{"identifier":"com.example.kite","identifierType":"bundleID"},"category":"location","identifier":"1","kind":"intervalEnd","timeStamp":"2026-12-29T09:00:10.000+02:00","type":"access"}
        {"accessor":{"identifier":"com.example.kite","identifierType":"bundleID"},"category":"location","identifier":"2","kind":"intervalBegin","timeStamp":"2026-12-29T11:00:00+02:00","type":"access"}
        not json
        {"domain":"T.AppsFlyer.com","firstTimeStamp":"2026-12-28T09:00:00.000+02:00","timeStamp":"2026-12-29T12:00:00.000+02:00","hits":7,"type":"networkActivity","domainOwner":"","bundleID":"com.example.kite"}
        {"domain":"example.com","timeStamp":"2026-12-29T12:00:00.000+02:00","hits":30,"type":"networkActivity","bundleID":"com.example.kite"}
        {"domain":"example.com","timeStamp":"2026-12-29T13:00:00.000+02:00","hits":2,"type":"networkActivity","bundleID":"com.example.kite"}
        """
        let report = try PrivacyReport(Data(text.utf8))
        let use = try XCTUnwrap(report.use(of: .location, by: "com.example.kite"))
        XCTAssertEqual(use.count, 2, "The end of a use isn’t another one")
        XCTAssertEqual(use.last, ISO8601DateFormatter().date(from: "2026-12-29T09:00:00Z"))
        XCTAssertNil(report.use(of: .camera, by: "com.example.kite"))
        XCTAssertEqual(report.contacts["com.example.kite"], [.init(domain: "example.com", hits: 32), .init(domain: "t.appsflyer.com", hits: 7)])
        XCTAssertEqual(report.trackers(of: "com.example.kite").map(\.domain), ["t.appsflyer.com"])
        XCTAssertEqual(try JSONDecoder().decode(PrivacyReport.self, from: JSONEncoder().encode(report)), report)
        XCTAssertThrowsError(try PrivacyReport(Data("{\"hello\": 1}\n".utf8)))
        XCTAssertThrowsError(try PrivacyReport(Data([0, 1, 2, 255])))
        XCTAssertTrue(Trackers.isTracker("eu-west.events.appsflyer.com"))
        XCTAssertFalse(Trackers.isTracker("notappsflyer.com"))
    }
}
