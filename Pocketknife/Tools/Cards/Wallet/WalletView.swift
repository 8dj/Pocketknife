import PassKit
import SwiftUI
import UniformTypeIdentifiers

/// Where the certificate for Wallet comes from. It's only needed once.
struct WalletView: View {
    @ObservedObject private var model = WalletModel.shared
    @State private var shared: SharedFile?
    @State private var isOpening = false
    /// A .p12 file that waits for its password.
    @State private var locked: Data?
    @State private var isAskingForPassword = false
    @State private var password = ""
    @State private var isWrong = false
    @State private var isPreparing = false
    @State private var isAskingToRemove = false
    @State private var problem: String?

    var body: some View {
        ToolPage(title: "Apple Wallet", backLabel: "Back to Cards") {
            if let certificate = model.certificate { ready(certificate) } else { setup }
            if let problem {
                Label(problem, systemImage: "exclamationmark.circle.fill")
                    .foregroundStyle(Theme.warning)
                    .padding(.horizontal, 6)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if model.certificate == nil {
                if #available(iOS 27.0, *) { byWallet }
                FinePrint("The secret key never leaves this iPhone. If Safari wants to install the certificate, download it on a computer and send it over.")
            } else {
                FinePrint("Tap Add to Apple Wallet under a card.")
            }
        }
        .sheet(item: $shared) { ShareSheet(file: $0) }
        .fileImporter(isPresented: $isOpening, allowedContentTypes: [.x509Certificate, .pkcs12, .data]) { result in
            if case .success(let url) = result { Task { await open(url) } }
        }
        .alert("Password of the file", isPresented: $isAskingForPassword) {
            SecureField("Password", text: $password)
            Button("Open") {
                let typed = password
                password = ""
                if let locked { Task { await open(locked, password: typed) } }
            }
            Button("Cancel", role: .cancel) { password = "" }
        } message: {
            if isWrong { Text("That wasn’t it. Try again.") }
        }
        .confirmationDialog("Remove this certificate?", isPresented: $isAskingToRemove, titleVisibility: .visible) {
            Button("Remove", role: .destructive) { withAnimation { model.forgetCertificate() } }
        } message: {
            Text("Cards that are in Wallet stay there.")
        }
    }

    // MARK: - Setting it up

    private var setup: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 8) {
                Text("One certificate first").font(.title3.bold()).foregroundStyle(Theme.text)
                Text("Wallet only takes cards that are signed with a certificate from Apple, and only paid developer accounts get one. You do this once.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            step(1, "Save the request", "A small file for Apple. Put it in Files.", button: "Save request", isBusy: isPreparing) { Task { await prepare() } }
            step(2, "Get the certificate", "On Apple’s page, choose **Pass Type ID Certificate** and hand in the request. If it asks for a Pass Type ID, make one under **Identifiers** first.", button: "Open Apple’s page") {
                UIApplication.shared.open(URL(string: "https://developer.apple.com/account/resources/certificates/add")!)
            }
            step(3, "Open it here", "The .cer file you get, or a .p12 file you already have.", button: "Open certificate") { isOpening = true }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func step(_ number: Int, _ title: String, _ text: LocalizedStringKey, button: String, isBusy: Bool = false, action: @escaping () -> Void) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Text("\(number)")
                .font(.subheadline.bold())
                .foregroundStyle(Theme.glassSecondary)
                .frame(width: 28, height: 28)
                .background(Theme.chip, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.body.weight(.semibold)).foregroundStyle(Theme.text).padding(.top, 3)
                Text(text).font(.subheadline).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
                Button(action: action) {
                    Text(button).opacity(isBusy ? 0 : 1).overlay { if isBusy { ProgressView().tint(.white) } }
                }
                .buttonStyle(PillButtonStyle())
                .disabled(isBusy)
                .padding(.top, 8)
            }
        }
    }

    private var byWallet: some View {
        Group {
            SectionLabel("No paid account?")
            VStack(alignment: .leading, spacing: 12) {
                Text("Wallet can make a card by itself, in its own designs. Tap + there, then **Create a Pass**.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Open Wallet") { Task { if await !UIApplication.shared.open(URL(string: "shoebox://")!) { problem = "Wallet didn’t open. You find it on your Home Screen." } } }
                    .buttonStyle(PillButtonStyle(isProminent: false))
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        }
    }

    private func prepare() async {
        problem = nil
        isPreparing = true
        defer { isPreparing = false }
        do { shared = try await model.request() } catch { problem = error.localizedDescription }
    }

    private func open(_ url: URL) async {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        // Certificates are tiny, but anything can be chosen here.
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 1_000_000, let data = try? Data(contentsOf: url) else {
            problem = PassProblem.noCertificate.localizedDescription
            return
        }
        isWrong = false
        await open(data)
    }

    private func open(_ data: Data, password: String = "") async {
        problem = nil
        do {
            try await model.open(data, password: password)
            locked = nil
        } catch PassProblem.wrongPassword {
            isWrong = locked != nil
            locked = data
            // The dialog from before has to be gone.
            try? await Task.sleep(for: .milliseconds(500))
            isAskingForPassword = true
        } catch {
            locked = nil
            problem = error.localizedDescription
        }
    }

    // MARK: - When it's there

    private func ready(_ certificate: PassCertificate) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                CheckBadge(size: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Ready").font(.title3.bold()).foregroundStyle(Theme.text)
                    Text("Until \(certificate.end.formatted(date: .long, time: .omitted))").font(.subheadline).foregroundStyle(Theme.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            Text(certificate.passType).font(.footnote.monospaced()).foregroundStyle(Theme.secondary).textSelection(.enabled)
            Button("Remove certificate") { isAskingToRemove = true }.buttonStyle(MainButtonStyle(tint: Theme.chip, label: Theme.text))
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

/// Apple's own button, as it looks everywhere.
struct AddToWalletButton: UIViewRepresentable {
    let action: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(action: action) }

    func makeUIView(context: Context) -> PKAddPassButton {
        let button = PKAddPassButton(addPassButtonStyle: .black)
        button.addTarget(context.coordinator, action: #selector(Coordinator.tap), for: .touchUpInside)
        return button
    }

    func updateUIView(_ button: PKAddPassButton, context: Context) {
        context.coordinator.action = action
        // Black on black needs an edge.
        button.addPassButtonStyle = context.environment.colorScheme == .dark ? .blackOutline : .black
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView button: PKAddPassButton, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? button.intrinsicContentSize.width, height: proposal.height ?? button.intrinsicContentSize.height)
    }

    final class Coordinator: NSObject {
        var action: () -> Void
        init(action: @escaping () -> Void) { self.action = action }
        @objc func tap() { action() }
    }
}

/// iOS's own sheet, which shows the card and asks.
struct WalletSheet: UIViewControllerRepresentable {
    let controller: PKAddPassesViewController
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator { dismiss() } }

    func makeUIViewController(context: Context) -> PKAddPassesViewController {
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: PKAddPassesViewController, context: Context) {}

    final class Coordinator: NSObject, PKAddPassesViewControllerDelegate {
        let finish: () -> Void
        init(finish: @escaping () -> Void) { self.finish = finish }
        func addPassesViewControllerDidFinish(_ controller: PKAddPassesViewController) { finish() }
    }
}
