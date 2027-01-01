import SwiftUI

/// Everything on the Tools page besides Location, which has a card of its own.
enum Tool: String, CaseIterable, Identifiable {
    case battery, performance, console, checkup, diagnostics
    case wifi, blocker, traffic, capture
    case permissions, vault, metadata
    case photoCleaner, icons, saver
    case cards, island, homeScreen
    case jit, boost

    enum Group: String, CaseIterable, Identifiable {
        case device = "Device"
        case network = "Network"
        case privacy = "Privacy"
        case media = "Media"
        case customize = "Customize"
        case power = "Power user"

        var id: String { rawValue }
        var tools: [Tool] { Tool.allCases.filter { $0.group == self } }
    }

    var id: String { rawValue }

    var group: Group {
        switch self {
        case .battery, .performance, .console, .checkup, .diagnostics: return .device
        case .wifi, .blocker, .traffic, .capture: return .network
        case .permissions, .vault, .metadata: return .privacy
        case .photoCleaner, .icons, .saver: return .media
        case .cards, .island, .homeScreen: return .customize
        case .jit, .boost: return .power
        }
    }

    var title: String {
        switch self {
        case .battery: return "Battery"
        case .performance: return "Performance"
        case .console: return "Console"
        case .checkup: return "Checkup"
        case .diagnostics: return "Diagnostics"
        case .wifi: return "Wi-Fi check"
        case .blocker: return "Ad blocker"
        case .traffic: return "App traffic"
        case .capture: return "Packet capture"
        case .permissions: return "Permissions"
        case .vault: return "Vault"
        case .metadata: return "Metadata"
        case .photoCleaner: return "Photo cleaner"
        case .icons: return "Icon saver"
        case .saver: return "Media saver"
        case .cards: return "Cards"
        case .island: return "Dynamic Island"
        case .homeScreen: return "Home Screen"
        case .jit: return "JIT"
        case .boost: return "RAM boost"
        }
    }

    var symbol: String {
        switch self {
        case .battery: return "battery.100percent.bolt"
        case .performance: return "waveform.path.ecg"
        case .console: return "terminal"
        case .checkup: return "checklist"
        case .diagnostics: return "gauge.with.dots.needle.67percent"
        case .wifi: return "wifi"
        case .blocker: return "checkmark.shield"
        case .traffic: return "arrow.up.arrow.down"
        case .capture: return "point.3.connected.trianglepath.dotted"
        case .permissions: return "hand.raised"
        case .vault: return "lock"
        case .metadata: return "doc.text.magnifyingglass"
        case .photoCleaner: return "mappin.slash"
        case .icons: return "square.grid.2x2"
        case .saver: return "arrow.down.circle"
        case .cards: return "creditcard"
        case .island: return "platter.filled.top.iphone"
        case .homeScreen: return "apps.iphone"
        case .jit: return "bolt"
        case .boost: return "memorychip"
        }
    }

    @ViewBuilder
    var page: some View {
        switch self {
        case .battery: BatteryView()
        case .performance: PerformanceView()
        case .console: ConsoleView()
        case .checkup: CheckupView()
        case .diagnostics: DiagnosticsView()
        case .wifi: WifiView()
        case .blocker: BlockerView()
        case .traffic: TrafficView()
        case .capture: CaptureView()
        case .permissions: PermissionsView()
        case .vault: VaultView()
        case .metadata: MetadataView()
        case .photoCleaner: PhotoCleanerView()
        case .icons: IconsView()
        case .saver: SaverView()
        case .cards: CardsView()
        case .island: IslandToolView()
        case .homeScreen: HomeScreenView()
        case .jit: JitView()
        case .boost: BoostView()
        }
    }
}

/// The tools in their groups, three next to each other.
struct ToolGrid: View {
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(Tool.Group.allCases) { group in
                VStack(alignment: .leading, spacing: 10) {
                    Text(group.rawValue)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.secondary)
                        .padding(.leading, 6)
                        .accessibilityAddTraits(.isHeader)
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(group.tools) { tool in
                            NavigationLink { tool.page } label: { ToolTile(tool: tool) }
                                .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 10), count: textSize.isAccessibilitySize ? 2 : 3)
    }
}

private struct ToolTile: View {
    let tool: Tool

    var body: some View {
        VStack(spacing: 8) {
            ToolIcon(symbol: tool.symbol, size: 46)
            Text(tool.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, minHeight: 100)
        .card(cornerRadius: 24)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
