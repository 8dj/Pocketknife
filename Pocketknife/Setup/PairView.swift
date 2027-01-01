import SwiftUI

/// Pairing, and the page that follows it. On iOS 26 and older this only asks for a file.
struct PairView: View {
    let close: () -> Void

    @StateObject private var session = PairingSession()
    @State private var isImporting = false
    @State private var importProblem: String?
    @State private var didImport = false

    var body: some View {
        Group {
            if session.phase == .paired || didImport {
                paired
            } else if DeviceInfo.canPairItself {
                pairing
            } else {
                filePicker
            }
        }
        .background(Theme.background.ignoresSafeArea())
        .tint(Theme.accent)
        .pairingFileImporter(isPresented: $isImporting, problem: $importProblem) { didImport = true }
        .onAppear {
            if DeviceInfo.canPairItself { session.start() }
        }
        .onDisappear { session.cancel() }
    }

    // MARK: - iOS 27 and later

    private var pairing: some View {
        page(title: "Your code") {
            Text(codeNote).foregroundStyle(Theme.glassSecondary)

            if case .failed(let message) = session.phase {
                Text(message)
                    .foregroundStyle(Theme.text)
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card()
            } else {
                CodeTiles(code: code)
            }

            VStack(alignment: .leading, spacing: 18) {
                step(1, "Open Settings, then **Privacy & Security**, then **Developer Mode**")
                step(2, "Scroll down and tap **Pair with Pocketknife**")
                step(3, "Type your iPhone passcode, then the code")
            }
        } bottom: {
            if case .failed = session.phase {
                Button("Try again") { session.retry() }.buttonStyle(MainButtonStyle())
            } else {
                Text(code == nil ? "Waiting for you to pair. Stay on Wi-Fi." : "Type the code in Settings.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
                Button("Open Settings") { openSettings() }.buttonStyle(MainButtonStyle())
            }
        }
    }

    private var code: String? {
        if case .code(let code) = session.phase { return code }
        return nil
    }

    private var codeNote: String {
        switch (code == nil, session.showsCodeOutside) {
        case (true, true): return "It shows up once you tap Pair in Settings. You’ll be able to see it there too."
        case (true, false): return "It shows up once you tap Pair in Settings. Come back here to read it."
        case (false, true): return "You’ll be able to see it in Settings too."
        case (false, false): return "Remember it, then type it in Settings."
        }
    }

    /// iOS has no public link to the Developer Mode page, so this gets as close as it can.
    private func openSettings() {
        Task {
            for address in ["App-prefs:", UIApplication.openSettingsURLString] {
                if let url = URL(string: address), await UIApplication.shared.open(url) { return }
            }
        }
    }

    // MARK: - iOS 26 and older

    private var filePicker: some View {
        page(title: "Add your pairing file") {
            Text("Pairing without a computer needs iOS 27. On \(DeviceInfo.system) you make a file on a computer once.")
                .foregroundStyle(Theme.glassSecondary)
            VStack(alignment: .leading, spacing: 18) {
                step(1, "On a computer, open **idevice_pair** and plug in this iPhone, unlocked")
                step(2, "Choose **Remote pairing**, then create the file")
                step(3, "Send the file to this iPhone and choose it here")
            }
        } bottom: {
            Link("Get idevice_pair", destination: URL(string: "https://github.com/jkcoxson/idevice_pair/releases")!)
                .font(.body.weight(.semibold))
                .frame(minHeight: 44)
            Button("Choose file") { isImporting = true }.buttonStyle(MainButtonStyle())
        }
    }

    // MARK: - Done

    private var paired: some View {
        VStack(spacing: 18) {
            Spacer()
            CheckBadge(size: 84)
            Text("You’re paired")
                .font(.largeTitle.bold())
                .foregroundStyle(Theme.text)
                .accessibilityAddTraits(.isHeader)
            Text("You only need to do this again if you change your passcode.")
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.glassSecondary)
            Spacer()
            Button("Continue", action: close).buttonStyle(MainButtonStyle())
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity)
    }

    // MARK: - Layout

    private func page(
        title: String,
        @ViewBuilder content: () -> some View,
        @ViewBuilder bottom: () -> some View
    ) -> some View {
        VStack(spacing: 12) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    GlassRoundButton(symbol: "xmark", label: "Close", action: close)
                        .padding(.leading, -8)
                    VStack(alignment: .leading, spacing: 24) {
                        Text(title)
                            .font(.largeTitle.bold())
                            .foregroundStyle(Theme.text)
                            .padding(.bottom, -16)
                            .accessibilityAddTraits(.isHeader)
                        content()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 8)
            }
            .scrollBounceBehavior(.basedOnSize)
            bottom()
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 16)
    }

    private func step(_ number: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Text("\(number)")
                .font(.subheadline.bold())
                .foregroundStyle(Theme.glassSecondary)
                .frame(width: 28, height: 28)
                .background(Theme.chip, in: Circle())
            Text(text)
                .foregroundStyle(Theme.text)
                .padding(.top, 2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Six tiles that stay empty until iOS asks for the code.
private struct CodeTiles: View {
    let code: String?

    var body: some View {
        let digits = Array(code ?? "")
        HStack(spacing: 6) {
            ForEach(0..<6, id: \.self) { index in
                Text(index < digits.count ? String(digits[index]) : "•")
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(index < digits.count ? Theme.accent : Theme.secondary.opacity(0.5))
                    .frame(maxWidth: .infinity, minHeight: 64)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .padding(.trailing, index == 2 ? 14 : 0)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(code.map { "Pairing code \($0.map(String.init).joined(separator: " "))" } ?? "Waiting for the code")
    }
}
