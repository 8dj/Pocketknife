import WebKit

/// Opens pages the way Safari does, out of sight. Some sites only show what they have to a real browser.
/// It shares its logins with the login page for Instagram, and nothing else in the app can see them.
@MainActor
final class PageBrowser: NSObject, WKNavigationDelegate {
    /// Sites give computers a page that works in a browser, and iPhones one that wants their app.
    nonisolated static let desktop = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.6 Safari/605.1.15"

    private let view: WKWebView
    private var failure: Error?

    init(agent: String? = desktop) {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        // Nothing may start to play out of sight.
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        view = WKWebView(frame: CGRect(x: 0, y: 0, width: 1_200, height: 900), configuration: configuration)
        view.customUserAgent = agent
        super.init()
        view.navigationDelegate = self
        // Pages that aren't in a window are put to sleep.
        view.alpha = 0.011
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
        let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        window?.insertSubview(view, at: 0)
    }

    func close() {
        view.stopLoading()
        view.navigationDelegate = nil
        view.removeFromSuperview()
    }

    func open(_ url: URL) {
        failure = nil
        view.load(URLRequest(url: url, timeoutInterval: 30))
    }

    var address: URL? { view.url }

    /// Asks the page again and again until it has an answer.
    func wait<Value>(seconds: Double, for look: (WKWebView) async throws -> Value?) async throws -> Value? {
        let end = Date.now.addingTimeInterval(seconds)
        while Date.now < end {
            try Task.checkCancellation()
            if let failure { throw failure }
            if let value = try await look(view) { return value }
            try await Task.sleep(for: .milliseconds(400))
        }
        return nil
    }

    /// Runs on the page with its logins. `arguments` become variables there.
    func run(_ script: String, _ arguments: [String: Any] = [:]) async throws -> Any? {
        try await view.callAsyncJavaScript(script, arguments: arguments, contentWorld: .defaultClient)
    }

    func text(_ expression: String) async -> String? {
        try? await view.callAsyncJavaScript("return \(expression)", contentWorld: .defaultClient) as? String
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation?, withError error: Error) {
        // Moving on to another page cancels the first one, which is fine.
        if (error as? URLError)?.code != .cancelled, (error as NSError).code != 102 { failure = error }
    }

    /// The cookies a download needs, so the server knows it is the same visitor.
    static func cookies(for url: URL) async -> String? {
        let host = url.host() ?? ""
        let cookies = await WKWebsiteDataStore.default().httpCookieStore.allCookies().filter { cookie in
            let domain = cookie.domain.hasPrefix(".") ? String(cookie.domain.dropFirst()) : cookie.domain
            return host == domain || host.hasSuffix(".\(domain)")
        }
        return cookies.isEmpty ? nil : cookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
    }
}
