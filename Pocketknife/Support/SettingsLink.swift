import UIKit

/// iOS has no public links to most pages in Settings, so each tries the closest one that opens.
enum SettingsLink {
    enum Page { case profiles, developerMode, privacyReport, wifi, thisApp, app(String) }

    @MainActor
    static func open(_ page: Page) {
        let addresses: [String]
        switch page {
        case .profiles: addresses = ["App-prefs:General&path=ManagedConfigurationList", "App-prefs:General", "App-prefs:"]
        case .developerMode: addresses = ["App-prefs:Privacy&path=DEVELOPER_MODE", "App-prefs:Privacy", "App-prefs:"]
        case .privacyReport: addresses = ["App-prefs:Privacy&path=PRIVACY_REPORT", "App-prefs:Privacy", "App-prefs:"]
        case .wifi: addresses = ["App-prefs:WIFI", "App-prefs:"]
        case .thisApp: addresses = []
        case .app(let id): addresses = ["App-prefs:\(id)", "App-prefs:Privacy", "App-prefs:"]
        }
        Task {
            for address in addresses + [UIApplication.openSettingsURLString] {
                if let url = URL(string: address), await UIApplication.shared.open(url) { return }
            }
        }
    }
}
