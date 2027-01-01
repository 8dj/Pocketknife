import SwiftUI

struct RootView: View {
    enum Tab: Hashable { case tools, settings }

    @AppStorage(Preferences.Key.setupFinished) private var setupFinished = false
    @State private var tab: Tab = .tools
    @ObservedObject private var cards = CardsModel.shared

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            // Tools only exists after setup, so its location question doesn't cover the steps.
            if setupFinished {
                tabs.transition(.opacity)
            } else {
                SetupView { setupFinished = true }.transition(.opacity)
            }
        }
        .animation(.default, value: setupFinished)
        .fullScreenCover(item: $cards.shown) { card in
            ShownCard(card: card) { cards.shown = nil }.presentationBackground(.black)
        }
        // pocketknife://card, for shortcuts that open links.
        .onOpenURL { if $0.host() == "card" { cards.showFavorite() } }
    }

    private var tabs: some View {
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
    }
}
