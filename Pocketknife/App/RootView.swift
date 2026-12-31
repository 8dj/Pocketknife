import SwiftUI

struct RootView: View {
    enum Tab: Hashable { case tools, settings }

    @AppStorage(Preferences.Key.setupFinished) private var setupFinished = false
    @State private var tab: Tab = .tools

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack {
                ToolsView(openSettings: { tab = .settings })
            }
            .tabItem { Label("Tools", systemImage: "wrench.adjustable") }
            .tag(Tab.tools)

            NavigationStack {
                SettingsView()
            }
            .tabItem { Label("Settings", systemImage: "slider.horizontal.3") }
            .tag(Tab.settings)
        }
        .fullScreenCover(isPresented: Binding(get: { !setupFinished }, set: { setupFinished = !$0 })) {
            SetupView { setupFinished = true }
        }
    }
}
