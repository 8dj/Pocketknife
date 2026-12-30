import SwiftUI

/// First-time setup. The pairing step changes with the iOS version: iOS 27 can pair on
/// its own, and older versions need a file made on a computer.
struct SetupView: View {
    let finish: () -> Void

    @AppStorage(Preferences.Key.developerModeConfirmed) private var developerModeConfirmed = false
    @ObservedObject private var connection = Connection.shared
    @State private var isPairing = false
    @State private var isImporting = false
    @State private var importProblem: String?
    @Environment(\.openURL) private var openURL

    private var isDeveloperModeOn: Bool { DeviceInfo.developerMode ?? (developerModeConfirmed || connection.state == .ready) }
    private var isDone: Bool { isDeveloperModeOn && connection.isPaired && connection.isVPNOn }

    var body: some View {
        VStack(spacing: 12) {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Set up Pocketknife")
                            .font(.largeTitle.bold())
                            .foregroundStyle(Theme.text)
                            .accessibilityAddTraits(.isHeader)
                        Text(DeviceInfo.canPairItself
                             ? "Three steps on this iPhone. No computer."
                             : "Three steps. You need a computer once.")
                            .foregroundStyle(Theme.secondary)
                    }
                    .padding(.horizontal, 8)

                    VStack(spacing: 12) {
                        developerModeStep
                        pairingStep
                        vpnStep
                    }
                }
                .padding(.top, 36)
            }
            .scrollBounceBehavior(.basedOnSize)

            if DeviceInfo.canPairItself, !connection.isPaired {
                Button("I already have a pairing file") { isImporting = true }
                    .font(.body.weight(.semibold))
                    .frame(minHeight: 44)
            }
            Button(isDone ? "Done" : "Do this later", action: finish)
                .buttonStyle(MainButtonStyle(tint: isDone ? Theme.fill : Theme.chip, label: isDone ? .white : Theme.text))
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
        .background(Theme.background.ignoresSafeArea())
        .tint(Theme.accent)
        .fullScreenCover(isPresented: $isPairing) { PairView { isPairing = false } }
        .pairingFileImporter(isPresented: $isImporting, problem: $importProblem)
        .task {
            // Notices the VPN turning on without having to leave and come back.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                if DeviceInfo.isVPNOn != connection.isVPNOn { connection.check() }
            }
        }
    }

    private var developerModeStep: some View {
        SetupStep(number: 1, title: "Turn on Developer Mode",
                  detail: "It’s in Settings, under Privacy & Security. Your iPhone restarts once.",
                  state: isDeveloperModeOn ? .done : .now) {
            if DeviceInfo.developerMode == nil {
                Button("It’s on") { developerModeConfirmed = true }
            }
        }
    }

    private var pairingStep: some View {
        SetupStep(number: 2,
                  title: DeviceInfo.canPairItself ? "Pair with this iPhone" : "Add your pairing file",
                  detail: DeviceInfo.canPairItself
                      ? "Pocketknife shows a code, you type it in Settings."
                      : "Make one on a computer with idevice_pair. Choose Remote pairing, then send the file to this iPhone.",
                  state: connection.isPaired ? .done : isDeveloperModeOn ? .now : .next) {
            if DeviceInfo.canPairItself {
                Button("Start pairing") { isPairing = true }
            } else {
                Button("Choose file") { isImporting = true }
                Button("Get idevice_pair") { openURL(URL(string: "https://github.com/jkcoxson/idevice_pair/releases")!) }
            }
        }
    }

    private var vpnStep: some View {
        SetupStep(number: 3, title: "Connect LocalDevVPN",
                  detail: "Lets Pocketknife talk to your own iPhone. It’s free on the App Store.",
                  state: connection.isVPNOn ? .done : isDeveloperModeOn && connection.isPaired ? .now : .next) {
            Button("Connect") { VPNApp.open(with: openURL) }
        }
    }
}

private enum StepState { case done, now, next }

private struct SetupStep<Actions: View>: View {
    let number: Int
    let title: String
    let detail: String
    let state: StepState
    @ViewBuilder let actions: Actions

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            badge
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.text)
                    .padding(.top, 5)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if state == .now {
                    HStack(spacing: 8) { actions }
                        .buttonStyle(StepButtonStyle())
                        .padding(.top, 8)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .card()
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var badge: some View {
        if state == .done {
            CheckBadge(size: 32).accessibilityHidden(false).accessibilityLabel("Done")
        } else {
            Text("\(number)")
                .font(.body.bold())
                .foregroundStyle(state == .now ? .white : Theme.glassSecondary)
                .frame(width: 32, height: 32)
                .background(state == .now ? Theme.fill : Theme.chip, in: Circle())
        }
    }
}

private struct StepButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .frame(minHeight: 44)
            .background(Theme.fill, in: Capsule())
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

extension View {
    /// Picks a pairing file, checks it, and connects.
    func pairingFileImporter(isPresented: Binding<Bool>, problem: Binding<String?>, onSuccess: @escaping () -> Void = {}) -> some View {
        fileImporter(isPresented: isPresented, allowedContentTypes: PairingFile.types) { result in
            do {
                try PairingFile.importFile(at: result.get())
                Connection.shared.check()
                onSuccess()
            } catch {
                problem.wrappedValue = error.localizedDescription
            }
        }
        .alert("Pairing file", isPresented: Binding(get: { problem.wrappedValue != nil }, set: { if !$0 { problem.wrappedValue = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(problem.wrappedValue ?? "")
        }
    }
}
