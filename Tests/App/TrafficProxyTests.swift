import CFNetwork
import XCTest
@testable import Pocketknife

/// Real connections through App traffic, with the same kind of setting that the Wi-Fi settings make.
@MainActor
final class TrafficProxyTests: XCTestCase {
    private let recorder = TrafficRecorder.shared
    private var page: Task<Void, Never>?

    override func setUp() async throws {
        let isOnline = await Lookup.addresses(of: "example.com") != nil
        try XCTSkipIf(!isOnline, "No internet here")
        page = Task { await recorder.watch() }
    }

    override func tearDown() async throws {
        page?.cancel()
        recorder.stop()
    }

    private func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.connectionProxyDictionary = ["ProxyAutoConfigEnable": 1, "ProxyAutoConfigURLString": ProxyRules.address]
        configuration.timeoutIntervalForRequest = 30
        return URLSession(configuration: configuration)
    }

    private func listen() async throws {
        await recorder.start()
        XCTAssertTrue(recorder.isListening, "\(recorder.phase)")
    }

    private func status(_ address: String, over session: URLSession) async throws -> Int? {
        (try await session.data(from: URL(string: address)!).1 as? HTTPURLResponse)?.statusCode
    }

    func testAppsGoThroughIt() async throws {
        try await listen()
        let session = session()
        let secure = try await status("https://example.com/", over: session)
        let open = try await status("http://example.com/", over: session)
        XCTAssertEqual([secure, open], [200, 200])
        try await Task.sleep(for: .seconds(2))
        print("TRAFFIC visits: \(recorder.visits.map { "\($0.app) \($0.host):\($0.port) \($0.sent)/\($0.received)" })")
        let encrypted = try XCTUnwrap(recorder.visits.first { $0.host == "example.com" && $0.port == 443 })
        XCTAssertTrue(encrypted.isEncrypted)
        XCTAssertGreaterThan(encrypted.sent, 200)
        XCTAssertGreaterThan(encrypted.received, 1_000)
        XCTAssertEqual(encrypted.app, "Pocketknife", "iOS says which app it is")
        let readable = try XCTUnwrap(recorder.visits.first { $0.host == "example.com" && $0.port == 80 })
        XCTAssertFalse(readable.isEncrypted)
        XCTAssertNotNil(readable.end, "A page without encryption is over when it’s loaded")
        XCTAssertEqual(recorder.apps.first?.name, "Pocketknife")
    }

    /// The setting stays when Pocketknife is closed, and the internet has to go on without it.
    func testTheInternetWorksWithoutIt() async throws {
        let clock = ContinuousClock()
        var start = clock.now
        var answer = try await status("https://example.com/", over: session())
        XCTAssertEqual(answer, 200, "Nothing ever listened")
        print("TRAFFIC without it: \(clock.now - start)")

        try await listen()
        let session = session()
        answer = try await status("https://example.com/", over: session)
        XCTAssertEqual(answer, 200)
        try await Task.sleep(for: .seconds(2))
        let count = recorder.count
        XCTAssertGreaterThan(count, 0)
        recorder.stop()
        for (name, session) in [("the same app", session), ("another app", self.session())] {
            start = clock.now
            answer = try await status("https://www.apple.com/robots.txt?\(name.count)", over: session)
            XCTAssertEqual(answer, 200, name)
            print("TRAFFIC after it, \(name): \(clock.now - start)")
        }
        XCTAssertEqual(recorder.count, count, "It went on after Stop")

        try await listen()
        answer = try await status("https://example.com/?again", over: self.session())
        XCTAssertEqual(answer, 200)
        try await Task.sleep(for: .seconds(2))
        print("TRAFFIC started again: \(recorder.visits.map(\.host))")
        XCTAssertEqual(recorder.visits.map(\.host), ["example.com"])
    }

    func testBigFiles() async throws {
        try await listen()
        let session = session()
        let clock = ContinuousClock()
        var start = clock.now
        let (data, response) = try await session.data(from: URL(string: "https://speed.cloudflare.com/__down?bytes=25000000")!)
        try XCTSkipIf((response as? HTTPURLResponse)?.statusCode == 429, "Cloudflare has enough")
        XCTAssertEqual(data.count, 25_000_000)
        print("TRAFFIC 25 MB down: \(clock.now - start)")
        start = clock.now
        var upload = URLRequest(url: URL(string: "https://speed.cloudflare.com/__up")!)
        upload.httpMethod = "POST"
        let (_, sent) = try await session.upload(for: upload, from: Data(count: 5_000_000))
        XCTAssertEqual((sent as? HTTPURLResponse)?.statusCode, 200)
        print("TRAFFIC 5 MB up: \(clock.now - start)")
        try await Task.sleep(for: .seconds(2))
        XCTAssertGreaterThan(recorder.bytes, 30_000_000)
        XCTAssertLessThan(recorder.bytes, 33_000_000)
    }

    func testManyAtOnce() async throws {
        try await listen()
        let results = await withTaskGroup(of: Int?.self) { group in
            for index in 0..<40 {
                let session = session()
                group.addTask { @MainActor in try? await self.status("http\(index % 2 == 0 ? "s" : "")://example.com/?\(index)", over: session) }
            }
            return await group.reduce(into: [Int?]()) { $0.append($1) }
        }
        XCTAssertEqual(results.filter { $0 == 200 }.count, 40)
        try await Task.sleep(for: .seconds(2))
        XCTAssertEqual(recorder.count, 40)
    }

    func testAPlaceThatDoesNotExist() async throws {
        try await listen()
        let clock = ContinuousClock()
        let start = clock.now
        do {
            _ = try await status("https://does-not-exist.pocketknife.invalid/", over: session())
            XCTFail("It answered")
        } catch { print("TRAFFIC nowhere: \(error.localizedDescription) after \(clock.now - start)") }
        XCTAssertLessThan(clock.now - start, .seconds(20))
    }

    /// As iOS understands them, and not just as they are meant.
    func testTheRules() throws {
        for (address, goesThrough) in [
            ("https://example.com/", true), ("http://example.com/x", true), ("https://10.example.com/", true), ("http://192.168.1.1/", false),
            ("http://10.0.0.7:8080/", false), ("http://printer.local/", false), ("http://router/", false), ("http://172.20.1.1/", false), ("http://172.32.1.1/", true)
        ] {
            var problem: Unmanaged<CFError>?
            let list = CFNetworkCopyProxiesForAutoConfigurationScript(ProxyRules.text as CFString, URL(string: address)! as CFURL, &problem)?
                .takeRetainedValue() as? [[String: Any]]
            let kinds = try XCTUnwrap(list, address).map { $0[kCFProxyTypeKey as String] as? String }
            XCTAssertEqual(kinds.last, kCFProxyTypeNone as String, address)
            XCTAssertEqual(kinds.count, goesThrough ? 2 : 1, address)
            if goesThrough { XCTAssertEqual(list?.first?[kCFProxyPortNumberKey as String] as? Int, 8199) }
        }
    }
}
