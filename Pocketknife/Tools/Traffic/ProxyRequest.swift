import Foundation

/// The first thing an app says to a proxy: where it wants to go, and often who it is.
struct ProxyRequest: Equatable {
    enum Kind: Equatable {
        /// "Connect me and stay out of it." Everything encrypted comes this way.
        case tunnel
        /// A page without encryption, which the proxy has to fetch.
        case page
        /// iOS asking for the rules in `ProxyRules`.
        case rules
    }

    enum Reading: Equatable {
        /// The rest hasn't arrived yet.
        case incomplete
        /// Not something a proxy can help with.
        case unusable
        /// What came right behind the request belongs to it, so it goes along.
        case complete(ProxyRequest, rest: Data)
    }

    let kind: Kind
    let host: String
    let port: UInt16
    let agent: String?
    /// The request as the website expects it.
    let forwarded: Data

    /// No sensible request is longer than this.
    static let limit = 65_536

    static func read(_ data: Data) -> Reading {
        guard let end = data.range(of: Data("\r\n\r\n".utf8)) else { return data.count < limit ? .incomplete : .unusable }
        let lines = String(decoding: data[data.startIndex..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
        let words = lines[0].split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        guard words.count == 3, words[2].hasPrefix("HTTP/1.") else { return .unusable }
        let (method, target) = (words[0], words[1])
        let headers = lines.dropFirst()
        func value(of name: String) -> String? {
            headers.first { $0.lowercased().hasPrefix(name + ":") }?.dropFirst(name.count + 1).trimmingCharacters(in: .whitespaces)
        }
        let agent = value(of: "user-agent")
        let rest = Data(data[end.upperBound...])

        if method == "CONNECT" {
            guard let (host, port) = place(target, usual: nil) else { return .unusable }
            return .complete(ProxyRequest(kind: .tunnel, host: host, port: port, agent: agent, forwarded: Data()), rest: rest)
        }
        if target.hasPrefix("/") {
            return .complete(ProxyRequest(kind: .rules, host: "", port: 0, agent: agent, forwarded: Data()), rest: rest)
        }
        guard target.lowercased().hasPrefix("http://") else { return .unusable }
        let address = target.dropFirst("http://".count)
        let split = address.firstIndex { "/?#".contains($0) } ?? address.endIndex
        guard let (host, port) = place(String(address[..<split]), usual: 80) else { return .unusable }
        let path = address[split...].hasPrefix("/") ? String(address[split...]) : "/" + address[split...]

        // These are between the app and the proxy. One connection carries one page, so that the next one may go
        // somewhere else.
        let isUpgrade = value(of: "upgrade") != nil
        let dropped = ["proxy-connection:", "proxy-authorization:"] + (isUpgrade ? [] : ["connection:", "keep-alive:"])
        let kept = headers.filter { line in !dropped.contains { line.lowercased().hasPrefix($0) } }
        let text = (["\(method) \(path) HTTP/1.1"] + kept + (isUpgrade ? [] : ["Connection: close"])).joined(separator: "\r\n") + "\r\n\r\n"
        return .complete(ProxyRequest(kind: .page, host: host, port: port, agent: agent, forwarded: Data(text.utf8)), rest: rest)
    }

    /// "example.com:443" or "[2001:db8::1]:443".
    private static func place(_ text: String, usual: UInt16?) -> (host: String, port: UInt16)? {
        // Names and passwords may come first, and are nobody's business.
        let text = text.split(separator: "@").last.map(String.init) ?? ""
        let host, rest: String
        if text.hasPrefix("["), let end = text.firstIndex(of: "]") {
            (host, rest) = (String(text[text.index(after: text.startIndex)..<end]), String(text[text.index(after: end)...]))
        } else {
            let colon = text.lastIndex(of: ":") ?? text.endIndex
            (host, rest) = (String(text[..<colon]), String(text[colon...]))
        }
        guard !host.isEmpty, let port = rest.isEmpty ? usual : UInt16(rest.dropFirst()), port > 0 else { return nil }
        return (host.lowercased(), port)
    }
}

/// What iOS should send through Pocketknife. iOS fetches this from the address in the Wi-Fi settings.
enum ProxyRules {
    static let port: UInt16 = 8199
    static let address = "http://127.0.0.1:\(port)"

    /// The last word is what keeps the internet working while Pocketknife is closed.
    static let text = """
        function FindProxyForURL(url, host) {
          if (isPlainHostName(host) || shExpMatch(host, "*.local") || /^(127|10|192\\.168|169\\.254|172\\.(1[6-9]|2[0-9]|3[01]))\\.[0-9.]+$/.test(host) || host.indexOf(":") >= 0) return "DIRECT";
          return "PROXY 127.0.0.1:\(port); DIRECT";
        }

        """

    static var answer: Data {
        let body = Data(text.utf8)
        let head = "HTTP/1.1 200 OK\r\nContent-Type: application/x-ns-proxy-autoconfig\r\nContent-Length: \(body.count)\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
        return Data(head.utf8) + body
    }

    /// Whether iOS's own settings, as `CFNetworkCopySystemProxySettings` gives them, lead here.
    static func isSet(in settings: [String: Any]) -> Bool {
        let isOn = (settings["ProxyAutoConfigEnable"] as? NSNumber)?.boolValue ?? (settings["ProxyAutoConfigEnable"] as? Int == 1)
        guard isOn, let text = settings["ProxyAutoConfigURLString"] as? String, let url = URL(string: text) else { return false }
        return url.port == Int(port) && ["127.0.0.1", "localhost"].contains(url.host ?? "")
    }
}
