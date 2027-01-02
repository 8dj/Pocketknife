import Foundation
import XCTest

final class TrafficTests: XCTestCase {
    private func read(_ text: String) -> ProxyRequest.Reading { ProxyRequest.read(Data(text.replacingOccurrences(of: "\n", with: "\r\n").utf8)) }

    private func request(_ text: String, file: StaticString = #filePath, line: UInt = #line) throws -> (ProxyRequest, String) {
        guard case .complete(let request, let rest) = read(text) else {
            XCTFail("\(read(text))", file: file, line: line)
            throw CancellationError()
        }
        return (request, String(decoding: rest, as: UTF8.self))
    }

    func testEncryptedConnections() throws {
        let (request, rest) = try request("CONNECT gateway.iCloud.com:443 HTTP/1.1\nHost: gateway.icloud.com\nUser-Agent: cloudd/2200.1 CFNetwork/3826 Darwin/27.0.0\nProxy-Connection: keep-alive\n\nhello")
        XCTAssertEqual(request.kind, .tunnel)
        XCTAssertEqual(request.host, "gateway.icloud.com")
        XCTAssertEqual(request.port, 443)
        XCTAssertEqual(request.agent, "cloudd/2200.1 CFNetwork/3826 Darwin/27.0.0")
        XCTAssertEqual(rest, "hello", "What comes right behind it belongs to the website")
        let (other, _) = try self.request("CONNECT [2001:db8::1]:8443 HTTP/1.1\n\n")
        XCTAssertEqual(other.host, "2001:db8::1")
        XCTAssertEqual(other.port, 8443)
        XCTAssertNil(other.agent)
    }

    func testPages() throws {
        let (request, rest) = try request("POST http://someone:secret@Example.com:8080/a/b?c=d HTTP/1.1\nHost: example.com:8080\nuser-agent: Kite/12\nConnection: keep-alive\nProxy-Connection: keep-alive\nContent-Length: 4\n\nbody")
        XCTAssertEqual(request.kind, .page)
        XCTAssertEqual(request.host, "example.com")
        XCTAssertEqual(request.port, 8080)
        XCTAssertEqual(request.agent, "Kite/12")
        XCTAssertEqual(String(decoding: request.forwarded, as: UTF8.self), "POST /a/b?c=d HTTP/1.1\r\nHost: example.com:8080\r\nuser-agent: Kite/12\r\nContent-Length: 4\r\nConnection: close\r\n\r\n")
        XCTAssertEqual(rest, "body")
        for (address, path) in [("http://example.com", "/"), ("http://example.com/", "/"), ("http://example.com?q=1", "/?q=1"), ("HTTP://example.com/x", "/x")] {
            let (page, _) = try self.request("GET \(address) HTTP/1.1\nHost: example.com\n\n")
            XCTAssertEqual(page.port, 80, address)
            XCTAssertTrue(String(decoding: page.forwarded, as: UTF8.self).hasPrefix("GET \(path) HTTP/1.1\r\n"), address)
        }
        let (socket, _) = try self.request("GET http://example.com/chat HTTP/1.1\nHost: example.com\nUpgrade: websocket\nConnection: Upgrade\n\n")
        XCTAssertTrue(String(decoding: socket.forwarded, as: UTF8.self).contains("Connection: Upgrade\r\n"))
        XCTAssertFalse(String(decoding: socket.forwarded, as: UTF8.self).contains("close"))
    }

    func testWhatIsNoRequest() {
        XCTAssertEqual(read(""), .incomplete)
        XCTAssertEqual(read("CONNECT example.com:443 HTTP/1.1\nHost: exa"), .incomplete)
        for text in [
            "\n\n", "nonsense\n\n", "CONNECT example.com HTTP/1.1\n\n", "CONNECT :443 HTTP/1.1\n\n", "CONNECT example.com:0 HTTP/1.1\n\n",
            "CONNECT example.com:99999 HTTP/1.1\n\n", "GET https://example.com/ HTTP/1.1\n\n", "GET ftp://example.com/ HTTP/1.1\n\n",
            "GET http:///x HTTP/1.1\n\n", "SSH-2.0-OpenSSH\n\n", String(repeating: "x", count: ProxyRequest.limit)
        ] { XCTAssertEqual(read(text), .unusable, String(text.prefix(40))) }
        // Encryption right away, as when an app takes the port for a website.
        var hello = Data([22, 3, 1, 2, 0, 1, 0, 1, 252, 3, 3])
        XCTAssertEqual(ProxyRequest.read(hello), .incomplete)
        hello.append(contentsOf: [13, 10, 13, 10])
        XCTAssertEqual(ProxyRequest.read(hello), .unusable)
    }

    func testTheRules() throws {
        let (request, _) = try request("GET / HTTP/1.1\nHost: 127.0.0.1:8199\n\n")
        XCTAssertEqual(request.kind, .rules)
        let answer = String(decoding: ProxyRules.answer, as: UTF8.self).components(separatedBy: "\r\n\r\n")
        XCTAssertEqual(answer.count, 2)
        XCTAssertEqual(answer[1], ProxyRules.text)
        XCTAssertTrue(answer[0].contains("Content-Length: \(ProxyRules.text.utf8.count)"))

        XCTAssertTrue(ProxyRules.isSet(in: ["ProxyAutoConfigEnable": 1, "ProxyAutoConfigURLString": "http://127.0.0.1:8199"]))
        XCTAssertTrue(ProxyRules.isSet(in: ["ProxyAutoConfigEnable": 1, "ProxyAutoConfigURLString": "http://localhost:8199/"]))
        XCTAssertFalse(ProxyRules.isSet(in: ["ProxyAutoConfigEnable": 0, "ProxyAutoConfigURLString": "http://127.0.0.1:8199"]))
        XCTAssertFalse(ProxyRules.isSet(in: ["ProxyAutoConfigEnable": 1, "ProxyAutoConfigURLString": "http://127.0.0.1:8200"]))
        XCTAssertFalse(ProxyRules.isSet(in: ["ProxyAutoConfigEnable": 1, "ProxyAutoConfigURLString": "http://proxy.school.example:8199"]))
        XCTAssertFalse(ProxyRules.isSet(in: [:]))
    }

    func testNamesOfApps() {
        let safari = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/27.0 Mobile/15E148 Safari/604.1"
        let page = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148"
        let expected: [(String?, String?, String)] = [
            ("Kite/12 CFNetwork/3826.400 Darwin/24.0.0", "Kite", "Kite"),
            ("Pocket%20Kite/4 CFNetwork/3826 Darwin/24.0.0", "Pocket Kite", "Pocket Kite"),
            ("TikTok 30.0.0 rv:300014 (iPhone; iOS 27.0; en_US) Cronet", "TikTok", "TikTok"),
            ("WhatsApp/2.23.1 iOS/27.0 Device/iPhone", "WhatsApp", "WhatsApp"),
            ("com.google.ios.youtube/18.33.2 (iPhone14,3; U; CPU iOS 15_6 like Mac OS X)", "com.google.ios.youtube", "Youtube"),
            ("com.burbn.instagram/400 CFNetwork/3826", "com.burbn.instagram", "Instagram"),
            ("server-bag [iPhone OS,27.0,24A348,iPhone17,2]", "server-bag", "iOS updates"),
            ("cloudd/2200.1 CFNetwork/3826 Darwin/27.0.0", "cloudd", "iCloud"),
            (safari, "MobileSafari", "Safari"),
            (page, "com.apple.WebKit.Networking", "Web pages"),
            (page + " Instagram 400.0.0 (iPhone17,2; iOS 27_0; en_US)", "Instagram", "Instagram"),
            (page + " [FBAN/FBIOS;FBAV/500.0]", "Facebook", "Facebook"),
            (page + " CriOS/140.0 Mobile/15E148 Safari/604.1", "Chrome", "Chrome"),
            ("Weather v3 (iPhone)", "Weather", "Weather"), ("3DMark/2", "3DMark", "3DMark"),
            ("", nil, ""), ("  ", nil, ""), ("/1.0", nil, ""), (nil, nil, "")
        ]
        for (agent, name, shown) in expected {
            XCTAssertEqual(AgentName.app(in: agent), name, agent ?? "nil")
            if let name { XCTAssertEqual(AgentName.readable(name), shown) }
        }
    }

    func testTheLog() {
        var log = TrafficLog()
        let start = Date(timeIntervalSince1970: 1_000)
        let first = log.open(app: "Kite", host: "a.example", port: 443, isEncrypted: true, at: start)
        let second = log.open(app: "Kite", host: "b.example", port: 443, isEncrypted: true, at: start)
        let third = log.open(app: "", host: "a.example", port: 80, isEncrypted: false, at: start)
        log.move(first, app: "Kite", host: "a.example", sent: 100)
        log.move(first, app: "Kite", host: "a.example", received: 5_000)
        log.move(third, app: "", host: "a.example", sent: 10, received: 20)
        log.close(first, at: start.addingTimeInterval(2.5))
        log.close(first, at: start.addingTimeInterval(9))
        XCTAssertEqual(log.bytes, 5_130)
        XCTAssertEqual(log.ranking.map(\.id), ["Kite", ""])
        XCTAssertEqual(log.ranking[0].places, [.init(host: "a.example", bytes: 5_100, visits: 1), .init(host: "b.example", bytes: 0, visits: 1)])
        XCTAssertEqual(log.visits[first].end, start.addingTimeInterval(2.5), "It only ends once")
        XCTAssertEqual(log.visits[first].bytes, 5_100)
        XCTAssertNil(log.visits[second].end)
    }

    func testALongLogForgetsTheOldest() {
        var log = TrafficLog()
        let first = log.open(app: "Kite", host: "a.example", port: 443, isEncrypted: true)
        for index in 1..<20_000 { XCTAssertEqual(log.open(app: "Dice", host: "h\(index % 50).example", port: 443, isEncrypted: true), index) }
        XCTAssertLessThanOrEqual(log.visits.count, TrafficLog.limit)
        XCTAssertEqual(log.visits.last?.id, 19_999)
        // The old one is still open and goes on.
        log.move(first, app: "Kite", host: "a.example", received: 7)
        log.close(first)
        XCTAssertEqual(log.users["Kite"]?.bytes, 7)
        log.move(19_999, app: "Dice", host: "h49.example", received: 9)
        XCTAssertEqual(log.visits.last?.received, 9)
        XCTAssertEqual(log.count, 20_000)
    }

    func testTheTable() {
        var log = TrafficLog()
        let visit = log.open(app: "=Kite, \"the\" game", host: "app-measurement.com", port: 443, isEncrypted: true, at: Date(timeIntervalSince1970: 0))
        log.move(visit, app: "=Kite, \"the\" game", host: "app-measurement.com", sent: 1, received: 2)
        log.close(visit, at: Date(timeIntervalSince1970: 1.26))
        let lines = log.table { $0 }.components(separatedBy: "\r\n")
        XCTAssertEqual(lines[0], "Time,App,Host,Port,Encrypted,Bytes sent,Bytes received,Seconds,Ad tracker")
        XCTAssertTrue(lines[1].hasSuffix(",\"'=Kite, \"\"the\"\" game\",app-measurement.com,443,yes,1,2,1.3,yes"), lines[1])
        XCTAssertEqual(lines.count, 3)
    }

    func testTrackers() {
        for host in ["app-measurement.com", "x.y.doubleclick.net", "an.facebook.com", "abc.appsflyersdk.com"] { XCTAssertTrue(Trackers.isTracker(host), host) }
        for host in ["www.facebook.com", "apple.com", "notdoubleclick.net", "doubleclick.net.example.com", "localhost"] { XCTAssertFalse(Trackers.isTracker(host), host) }
        XCTAssertEqual(Set(Trackers.hosts).count, Trackers.hosts.count)
    }
}
