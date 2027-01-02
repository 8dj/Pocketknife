import Foundation

/// Which app is behind a connection. Nearly all of them introduce themselves with a text such as
/// "Kite/12 CFNetwork/3826.400 Darwin/24.0.0".
enum AgentName {
    /// What web pages say about the browser or app they are in, most telling first.
    private static let browsers = [
        ("FBAN/Messenger", "Messenger"), ("FBAN/", "Facebook"), ("FBIOS", "Facebook"), ("Instagram ", "Instagram"), ("musical_ly", "TikTok"),
        ("BytedanceWebview", "TikTok"), ("Snapchat/", "Snapchat"), ("Pinterest/", "Pinterest"), ("Twitter for", "X"), ("LinkedInApp", "LinkedIn"),
        ("CriOS/", "Chrome"), ("FxiOS/", "Firefox"), ("EdgiOS/", "Edge"), ("OPT/", "Opera"), ("OPiOS/", "Opera"), ("DuckDuckGo/", "DuckDuckGo"),
        ("Brave/", "Brave"), ("GSA/", "Google"), ("Safari/", "MobileSafari")
    ]

    /// The name the app goes by. Nil when it kept it to itself.
    static func app(in agent: String?) -> String? {
        guard let agent = agent.map({ $0.removingPercentEncoding ?? $0 })?.trimmingCharacters(in: .whitespaces), !agent.isEmpty else { return nil }
        if agent.hasPrefix("Mozilla/") {
            return browsers.first { agent.contains($0.0) }?.1 ?? "com.apple.WebKit.Networking"
        }
        // Names can contain spaces, and a version starts after a slash, or after a space with a number.
        var name = agent.prefix { $0 != "/" && $0 != "(" && $0 != "[" && $0 != ";" }
        if let version = name.range(of: #"\s+[vV]?\d"#, options: .regularExpression) { name = name[..<version.lowerBound] }
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// How to call it, for apps and parts of iOS nobody gave a better name. "com.example.ios.kite" becomes "Kite".
    static func readable(_ name: String) -> String {
        let friendly = ProcessName.friendly(name)
        let parts = name.split(separator: ".")
        guard friendly == name, parts.count > 2, !name.contains(" "), ["com", "net", "org", "io", "co", "me", "app", "jp", "de", "ph"].contains(parts[0].lowercased()) else { return friendly }
        let word = parts.last { !["ios", "app", "iphone", "mobile", "client", "release"].contains($0.lowercased()) } ?? parts[parts.count - 1]
        return word.prefix(1).uppercased() + word.dropFirst()
    }
}
