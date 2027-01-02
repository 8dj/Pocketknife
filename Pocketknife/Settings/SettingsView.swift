import SwiftUI

struct SettingsView: View {
    @AppStorage(Preferences.Key.keepRunning) private var keepRunning = true
    @ObservedObject private var connection = Connection.shared
    @State private var isPairing = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text("Settings")
                    .font(.largeTitle.bold())
                    .foregroundStyle(Theme.text)
                    .padding(.leading, 4)
                    .accessibilityAddTraits(.isHeader)

                connectionGroup

                SettingsGroup(title: "Location", note: "Stops iOS from ending your fake location when the screen turns off.") {
                    SettingsRow(isLast: true) {
                        Toggle("Keep running when locked", isOn: $keepRunning)
                            .tint(Theme.fill)
                            .onChange(of: keepRunning) { LocationModel.shared.keepRunningChanged() }
                    }
                }

                SettingsGroup(title: "About") {
                    SettingsRow {
                        NavigationLink { SelfTestView() } label: { LinkLabel(title: "Test all tools") }
                    }
                    SettingsRow {
                        NavigationLink { CreditsView() } label: { LinkLabel(title: "Credits and licenses") }
                    }
                    SettingsRow(isLast: true) {
                        ValueLabel(title: "Version", value: AppInfo.version)
                    }
                }

                footer
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
        .background(Theme.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .refreshable { await connection.check().value }
        .fullScreenCover(isPresented: $isPairing) {
            PairView { isPairing = false }
        }
    }

    private var connectionGroup: some View {
        SettingsGroup(title: "Connection", note: failure) {
            SettingsRow {
                StatusLabel(title: "This iPhone", value: connection.isPaired ? "Paired" : "Not paired", isGood: connection.isPaired)
            }
            SettingsRow {
                Button { VPNApp.open(with: openURL) } label: {
                    StatusLabel(title: "LocalDevVPN", value: connection.isVPNOn ? "On" : "Off", isGood: connection.isVPNOn)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens LocalDevVPN")
            }
            SettingsRow {
                StatusLabel(title: "Developer Mode", value: developerMode.value, isGood: developerMode.isGood)
            }
            SettingsRow(isLast: true) {
                HStack {
                    Button(connection.isPaired ? "Pair again" : "Pair this iPhone") { isPairing = true }
                    Spacer()
                    if connection.state.isBusy {
                        ProgressView()
                    } else if connection.isPaired {
                        Button("Check again") { connection.check() }
                    }
                }
                .foregroundStyle(Theme.accent)
            }
        }
    }

    private var failure: String? {
        if case .failed(let message) = connection.state { return message }
        return nil
    }

    /// When iOS won't say, a working connection proves it is on.
    private var developerMode: (value: String, isGood: Bool) {
        if DeviceInfo.developerMode ?? (connection.state == .ready) { return ("On", true) }
        return (DeviceInfo.developerMode == nil ? "Not checked yet" : "Off", false)
    }

    private var footer: some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(DeviceInfo.name).fontWeight(.semibold).foregroundStyle(Theme.text)
                    if let code = DeviceInfo.code {
                        Text(code).foregroundStyle(Theme.secondary)
                    }
                }
                Text(DeviceInfo.system).foregroundStyle(Theme.secondary)
            }
            .font(.subheadline)
            .textSelection(.enabled)
            Spacer()
            Link(destination: AppInfo.profile) {
                Image("GitHub")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 26, height: 26)
                    .foregroundStyle(Theme.text)
                    .frame(width: 48, height: 48)
                    .background(Theme.card, in: Circle())
            }
            .accessibilityLabel("8dj on GitHub")
        }
        .padding(.leading, 20)
        .padding(.trailing, 8)
    }
}

enum AppInfo {
    static let profile = URL(string: "https://github.com/8dj")!
    static let sourceCode = URL(string: "https://github.com/8dj/Pocketknife")!

    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    /// Tells test builds of the same version apart.
    static var build: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0" }
}

enum VPNApp {
    private static let store = URL(string: "https://apps.apple.com/app/localdevvpn/id6755608044")!

    /// Turns the VPN on and comes back, or opens the App Store when it isn't installed.
    static func open(with openURL: OpenURLAction) {
        openURL(URL(string: "localdevvpn://enable?scheme=pocketknife")!) { accepted in
            if !accepted { openURL(store) }
        }
    }
}

// MARK: - Building blocks

struct SettingsGroup<Content: View>: View {
    var title: String?
    var note: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.secondary)
                    .padding(.leading, 20)
                    .accessibilityAddTraits(.isHeader)
            }
            VStack(spacing: 0) { content }.card()
            if let note {
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(Theme.secondary)
                    .padding(.horizontal, 20)
            }
        }
    }
}

struct SettingsRow<Content: View>: View {
    var isLast = false
    @ViewBuilder let content: Content

    var body: some View {
        content
            .font(.body)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .padding(.trailing, 18)
            .overlay(alignment: .bottom) {
                if !isLast { Theme.line.frame(height: 1) }
            }
            .padding(.leading, 20)
    }
}

struct LinkLabel: View {
    let title: String

    var body: some View {
        HStack {
            Text(title).foregroundStyle(Theme.text)
            Spacer()
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.bold))
                .foregroundStyle(Theme.secondary)
                .accessibilityHidden(true)
        }
        .frame(minHeight: 52)
        .contentShape(Rectangle())
    }
}

private struct ValueLabel: View {
    let title: String
    let value: String

    var body: some View {
        HStack {
            Text(title).foregroundStyle(Theme.text)
            Spacer()
            Text(value).foregroundStyle(Theme.secondary)
        }
    }
}

private struct StatusLabel: View {
    let title: String
    let value: String
    let isGood: Bool

    var body: some View {
        HStack(spacing: 8) {
            Text(title).foregroundStyle(Theme.text)
            Spacer()
            Text(value).foregroundStyle(Theme.secondary)
            if isGood {
                CheckBadge()
            } else {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(.orange)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: 52)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
