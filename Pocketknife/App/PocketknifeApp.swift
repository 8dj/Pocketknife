import SwiftUI

@main
struct PocketknifeApp: App {
    @Environment(\.scenePhase) private var scenePhase

    init() {
        Preferences.registerDefaults()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .tint(Theme.accent)
                .onChange(of: scenePhase, initial: true) { _, phase in
                    if phase == .active { Connection.shared.check() }
                }
                .task { await LiveActivities.endLeftovers() }
                .task(id: scenePhase) {
                    if scenePhase == .active { await Connection.shared.watchVPN() }
                }
        }
    }
}
