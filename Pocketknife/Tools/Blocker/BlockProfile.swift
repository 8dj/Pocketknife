import Foundation

/// A settings profile that makes the whole iPhone look up addresses at AdGuard, which doesn't know any ads.
enum BlockProfile: String, CaseIterable, Identifiable {
    case ads, adsAndAdult

    var id: String { rawValue }

    private var server: String {
        self == .ads ? "https://dns.adguard-dns.com/dns-query" : "https://family.adguard-dns.com/dns-query"
    }

    private var addresses: [String] {
        self == .ads
            ? ["94.140.14.14", "94.140.15.15", "2a10:50c0::ad1:ff", "2a10:50c0::ad2:ff"]
            : ["94.140.14.15", "94.140.15.16", "2a10:50c0::bad1:ff", "2a10:50c0::bad2:ff"]
    }

    /// Both kinds share their identifiers, so installing one replaces the other.
    func data() throws -> Data {
        try PropertyListSerialization.data(fromPropertyList: [
            "PayloadType": "Configuration",
            "PayloadVersion": 1,
            "PayloadIdentifier": "com.8dj.pocketknife.adblocker",
            "PayloadUUID": "6C1E5B9A-3C0B-4C39-9E3A-7C2D7E4B5A10",
            "PayloadDisplayName": "Pocketknife ad blocker",
            "PayloadDescription": self == .ads
                ? "Blocks ads and trackers by using AdGuard’s DNS servers."
                : "Blocks ads, trackers and adult sites by using AdGuard’s DNS servers.",
            "PayloadRemovalDisallowed": false,
            "PayloadContent": [[
                "PayloadType": "com.apple.dnsSettings.managed",
                "PayloadVersion": 1,
                "PayloadIdentifier": "com.8dj.pocketknife.adblocker.dns",
                "PayloadUUID": "0E7A9C52-6B7D-4B0E-8A55-3B8B9B6E2F21",
                "PayloadDisplayName": "AdGuard DNS",
                "DNSSettings": ["DNSProtocol": "HTTPS", "ServerURL": server, "ServerAddresses": addresses]
            ]]
        ], format: .xml, options: 0)
    }

    /// What a website says when it hands over a profile.
    static func webAnswer(with profile: Data) -> Data {
        let head = [
            "HTTP/1.1 200 OK", "Content-Type: application/x-apple-aspen-config", "Content-Length: \(profile.count)",
            "Content-Disposition: attachment; filename=\"Pocketknife.mobileconfig\"", "Cache-Control: no-store", "Connection: close"
        ].joined(separator: "\r\n")
        return Data((head + "\r\n\r\n").utf8) + profile
    }

    // MARK: - Is it on?

    /// Addresses that only serve ads. With the blocker on they lead nowhere.
    static let adHosts = [
        "pagead2.googlesyndication.com", "googleads.g.doubleclick.net", "www.googleadservices.com", "ad.doubleclick.net",
        "adservice.google.com", "securepubads.g.doubleclick.net", "static.ads-twitter.com", "ads.yahoo.com"
    ]

    /// `nil` stands for an address that couldn't be looked up. Nil as the answer means that it can't be told.
    static func isBlocking(ordinary: [String]?, ads: [[String]?]) -> Bool? {
        guard let ordinary, ordinary.contains(where: leadsSomewhere) else { return nil }
        let blocked = ads.filter { addresses in !(addresses ?? []).contains(where: leadsSomewhere) }
        return blocked.count * 2 > ads.count
    }

    private static func leadsSomewhere(_ address: String) -> Bool {
        address != "0.0.0.0" && address != "::" && !address.hasPrefix("127.") && address != "::1"
    }
}
