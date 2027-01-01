import SwiftUI
import WebKit

/// The person's own login. It happens on Instagram's page, and only iOS's web view keeps it.
@MainActor
final class InstagramSession: ObservableObject {
    static let shared = InstagramSession()

    /// Nil until somebody looked.
    @Published private(set) var isLoggedIn: Bool?
    private var browser: PageBrowser?

    static let agent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.6 Mobile/15E148 Safari/604.1"
    private static let home = URL(string: "https://www.instagram.com/")!

    @discardableResult
    func check() async -> Bool {
        let cookies = await WKWebsiteDataStore.default().httpCookieStore.allCookies()
        let isIn = cookies.contains { $0.name == "sessionid" && $0.domain.hasSuffix("instagram.com") && !$0.value.isEmpty }
        if isLoggedIn != isIn { isLoggedIn = isIn }
        return isIn
    }

    func logOut() async {
        let store = WKWebsiteDataStore.default(), kinds = WKWebsiteDataStore.allWebsiteDataTypes()
        let records = await store.dataRecords(ofTypes: kinds).filter { $0.displayName.contains("instagram") || $0.displayName.contains("facebook") }
        await store.removeData(ofTypes: kinds, for: records)
        browser?.close()
        browser = nil
        await check()
    }

    /// Asks what the site itself asks. This only ever reads, so nothing here tells Instagram that a story was watched.
    func ask(_ path: String) async throws -> Loose {
        guard await check() else { throw SaverError.needsLogin("Instagram") }
        let (code, text) = try await fetch(path), answer = Loose(Data(text.utf8))
        if answer["message"].text == "login_required" || code == 401 || code == 403 { throw SaverError.needsLogin("Instagram") }
        if let message = answer["message"].text, message.contains("checkpoint") || message.contains("challenge") {
            throw SaverError.refused("Instagram", "Confirm that it’s you. Open Instagram, answer its question, and try again.")
        }
        guard code == 200, answer.exists else { throw SaverError.failed(code) }
        return answer
    }

    private func fetch(_ path: String) async throws -> (code: Int, text: String) {
        let script = """
        const answer = await fetch(path, {headers: {'X-IG-App-ID': '936619743392459', 'X-Requested-With': 'XMLHttpRequest'}, credentials: 'include'});
        return [answer.status, await answer.text()];
        """
        for _ in 0..<2 {
            let browser = try await ready()
            if let result = try? await browser.run(script, ["path": path]) as? [Any], let code = (result.first as? NSNumber)?.intValue, let text = result.last as? String {
                return (code, text)
            }
            try Task.checkCancellation()
            // iOS closes pages that are out of sight when it needs their memory, so the second try gets a new one.
            browser.close()
            self.browser = nil
        }
        throw URLError(.networkConnectionLost)
    }

    /// A small page of Instagram's, so that requests come from there. It has no scripts of its own.
    private func ready() async throws -> PageBrowser {
        if let browser { return browser }
        let browser = PageBrowser(agent: Self.agent)
        browser.open(Self.home.appending(path: "robots.txt"))
        let isThere = try await browser.wait(seconds: 20) { view in view.url?.host()?.hasSuffix("instagram.com") == true && !view.isLoading ? true : nil }
        guard isThere == true else {
            browser.close()
            throw URLError(.timedOut)
        }
        self.browser = browser
        return browser
    }
}

/// Instagram's own login page.
struct InstagramLogin: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var session = InstagramSession.shared

    var body: some View {
        NavigationStack {
            LoginPage()
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle("Instagram")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        .task {
            while !Task.isCancelled {
                if await session.check() { return dismiss() }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private struct LoginPage: UIViewRepresentable {
        func makeUIView(context: Context) -> WKWebView {
            let view = WKWebView()
            view.customUserAgent = InstagramSession.agent
            view.load(URLRequest(url: URL(string: "https://www.instagram.com/accounts/login/")!))
            return view
        }

        func updateUIView(_ view: WKWebView, context: Context) {}
    }
}
