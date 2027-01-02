import SwiftUI

@main
struct PocketknifeApp: App {
    @Environment(\.scenePhase) private var scenePhase

    init() {
        Preferences.registerDefaults()
        // Only there when the app was closed while something from the vault was open.
        VaultStore.removeOpenCopies()
        TemporaryFiles.removeLeftovers()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .tint(Theme.accent)
                .onChange(of: scenePhase, initial: true) { _, phase in
                    if phase == .active { Connection.shared.check() }
                    SharedTunnel.shared.setInBackground(phase == .background)
                }
                .task {
                    await LiveActivities.endLeftovers()
                    await PerformanceOverlay.endLeftover()
                    // Deliveries and the like go on where they were.
                    _ = IslandModel.shared
                }
                .task(id: scenePhase) {
                    if scenePhase == .active { await Connection.shared.watchVPN() }
                }
        }
    }
}
