import SwiftUI

@MainActor
final class BlockerModel: ObservableObject {
    enum State: Equatable { case checking, on, off, offline }

    @Published private(set) var state = State.checking
    @Published var problem: String?
    private var server: ProfileServer?
    private var background = UIBackgroundTaskIdentifier.invalid

    func check() async {
        async let ordinary = Lookup.addresses(of: "www.apple.com")
        // Others every time, so that an answer iOS remembered from before doesn't count.
        let hosts = BlockProfile.adHosts.shuffled().prefix(3)
        var ads: [[String]?] = []
        for host in hosts { ads.append(await Lookup.addresses(of: host)) }
        switch BlockProfile.isBlocking(ordinary: await ordinary, ads: ads) {
        case nil: state = .offline
        case true?: state = .on
        case false?: state = .off
        }
    }

    /// Hands the profile to Safari, which hands it to Settings.
    func turnOn(_ profile: BlockProfile) async {
        problem = nil
        do {
            let server = ProfileServer(profile: try profile.data())
            self.server?.stop()
            self.server = server
            let address = try await server.start()
            keepRunning()
            // Only Safari can do this, whichever browser is the usual one.
            let inSafari = URL(string: "x-safari-" + address.absoluteString)!
            if await !UIApplication.shared.open(inSafari), await !UIApplication.shared.open(address) {
                problem = "Safari didn’t open. Check that it’s installed and allowed in Screen Time."
            }
        } catch {
            problem = "Pocketknife couldn’t prepare the profile. Try again."
        }
    }

    /// Safari is in front while it fetches the profile.
    private func keepRunning() {
        endRunning()
        background = UIApplication.shared.beginBackgroundTask { [weak self] in
            MainActor.assumeIsolated { self?.endRunning() }
        }
        Task {
            try? await Task.sleep(for: .seconds(25))
            endRunning()
        }
    }

    private func endRunning() {
        guard background != .invalid else { return }
        UIApplication.shared.endBackgroundTask(background)
        background = .invalid
    }
}

struct BlockerView: View {
    @StateObject private var model = BlockerModel()
    @AppStorage("blockProfile") private var profile = BlockProfile.ads
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ToolPage(title: "Ad blocker") {
            status
            if let problem = model.problem {
                Label(problem, systemImage: "exclamationmark.circle.fill").foregroundStyle(Theme.warning).padding(.horizontal, 6)
            }
            SectionLabel("What to block")
            VStack(spacing: 0) {
                choice(.ads, "Ads and trackers")
                choice(.adsAndAdult, "Adult sites too", isLast: true)
            }
            .card()
            if model.state == .on { turnOffSteps } else { turnOnSteps }
            FinePrint("YouTube ads still get through. Blocking runs on AdGuard’s free servers, which see the names of the sites you look up.")
        }
        .task(id: scenePhase) {
            while !Task.isCancelled && scenePhase == .active {
                await model.check()
                try? await Task.sleep(for: .seconds(4))
            }
        }
    }

    private var status: some View {
        VStack(spacing: 16) {
            HStack(spacing: 16) {
                Image(systemName: model.state == .on ? "checkmark.shield.fill" : "shield")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(model.state == .on ? .white : Theme.text)
                    .frame(width: 60, height: 60)
                    .background(model.state == .on ? Theme.fill : Theme.chip, in: RoundedRectangle(cornerRadius: 19, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.title3.bold()).foregroundStyle(Theme.text)
                    Text(subtitle).font(.subheadline).foregroundStyle(Theme.secondary)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            if model.state == .on {
                Button("Turn off in Settings") { SettingsLink.open(.profiles) }
                    .buttonStyle(MainButtonStyle(tint: Theme.chip, label: Theme.text))
            } else {
                Button("Turn on") { Task { await model.turnOn(profile) } }
                    .buttonStyle(MainButtonStyle())
                    .disabled(model.state == .offline)
            }
        }
        .padding(18)
        .card()
    }

    private var title: String {
        switch model.state {
        case .checking: return "Checking…"
        case .on: return "Ads are blocked"
        case .off: return "Ads aren’t blocked"
        case .offline: return "You’re offline"
        }
    }

    private var subtitle: String {
        switch model.state {
        case .checking: return "This takes a moment"
        case .on: return "In Safari and most apps"
        case .off: return "Turn it on for the whole iPhone"
        case .offline: return "Connect to the internet first"
        }
    }

    private func choice(_ kind: BlockProfile, _ title: String, isLast: Bool = false) -> some View {
        SettingsRow(isLast: isLast) {
            Button {
                guard kind != profile else { return }
                profile = kind
                // A running blocker only changes with a new profile.
                if model.state == .on { Task { await model.turnOn(kind) } }
            } label: {
                HStack {
                    Text(title).foregroundStyle(Theme.text)
                    Spacer()
                    if profile == kind { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Theme.accent) }
                }
                .frame(minHeight: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(profile == kind ? .isSelected : [])
        }
    }

    private var turnOnSteps: some View {
        StepList(title: "iOS asks you to confirm", steps: [
            "Tap Turn on, then **Allow** in Safari",
            "Open Settings and tap **Profile Downloaded**, then **Install**",
            "Come back here. It says when it works"
        ])
    }

    private var turnOffSteps: some View {
        StepList(title: "To turn it off", steps: [
            "In Settings, open **General**, then **VPN & Device Management**",
            "Tap **Pocketknife ad blocker**, then **Remove Profile**"
        ])
    }
}

/// Numbered steps outside a card.
struct StepList: View {
    let title: String
    let steps: [LocalizedStringKey]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.secondary)
                .accessibilityAddTraits(.isHeader)
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .top, spacing: 14) {
                    Text("\(index + 1)")
                        .font(.subheadline.bold())
                        .foregroundStyle(Theme.glassSecondary)
                        .frame(width: 28, height: 28)
                        .background(Theme.chip, in: Circle())
                    Text(step)
                        .foregroundStyle(Theme.text)
                        .padding(.top, 2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
    }
}
