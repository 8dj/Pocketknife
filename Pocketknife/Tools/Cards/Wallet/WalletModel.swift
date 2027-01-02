import PassKit
import UIKit

/// Turns cards into signed passes and hands them to Wallet.
@MainActor
final class WalletModel: ObservableObject {
    static let shared = WalletModel()

    /// A pass in iOS's own sheet, which waits for an answer.
    struct Offer: Identifiable {
        let id: String
        let controller: PKAddPassesViewController
    }

    struct Failure { let card: String, problem: Problem }

    /// iPads have no Wallet.
    static let isThere = PKPassLibrary.isPassLibraryAvailable() && PKAddPassesViewController.canAddPasses()

    @Published private(set) var certificate: PassCertificate?
    /// Cards that are in Wallet, each with the link that opens it there.
    @Published private(set) var added: [String: URL] = [:]
    /// The card that is being signed.
    @Published private(set) var making: String?
    @Published var offer: Offer?
    @Published private(set) var failure: Failure?

    private let keychain: WalletKeychain
    /// Passes that went into Wallet. iOS only says whether one is there when it gets to see it.
    private let folder: URL
    private var identity: WalletIdentity?
    private var isLoaded = false

    init(keychain: WalletKeychain = WalletKeychain(), folder: URL = .cachesDirectory.appending(path: "Passes", directoryHint: .isDirectory)) {
        self.keychain = keychain
        self.folder = folder
    }

    func refresh() async {
        if !isLoaded {
            isLoaded = true
            #if targetEnvironment(simulator)
            if UserDefaults.standard.bool(forKey: "simulatedWallet") { if let madeUp = try? WalletIdentity.madeUp() { show(madeUp) } }
            #endif
            if identity == nil, let found = await Task.detached(operation: { [keychain] in keychain.load() }).value { show(found) }
        }
        guard Self.isThere else { return }
        added = await Task.detached { [folder] in
            let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            let library = PKPassLibrary()
            return files.reduce(into: [String: URL]()) { links, file in
                guard let data = try? Data(contentsOf: file), let pass = try? PKPass(data: data), library.containsPass(pass), let link = pass.passURL else {
                    // It was taken out of Wallet.
                    try? FileManager.default.removeItem(at: file)
                    return
                }
                links[file.deletingPathExtension().lastPathComponent] = link
            }
        }.value
    }

    // MARK: - The certificate

    func request() async throws -> SharedFile {
        let data = try await Task.detached { [keychain] in try keychain.request() }.value
        return SharedFile(name: PassRequest.fileName, data: data)
    }

    /// Throws `wrongPassword` when the file needs one.
    func open(_ file: Data, password: String = "") async throws {
        let found = try await Task.detached { [keychain] in
            let found = try keychain.open(file, password: password)
            try keychain.save(found)
            return found
        }.value
        show(found)
    }

    func forgetCertificate() {
        keychain.delete()
        identity = nil
        certificate = nil
        failure = nil
    }

    private func show(_ found: WalletIdentity) {
        identity = found
        certificate = found.certificate
        failure = nil
    }

    // MARK: - Cards

    func add(_ card: CardsModel.Card) async {
        guard making == nil, let identity else { return }
        making = card.id
        failure = nil
        defer { making = nil }
        do {
            try identity.certificate.check()
            let data = try await Task.detached(priority: .userInitiated) {
                let pictures = PassPictures(card.picture)
                return try identity.pass(description: PassFile.description(id: card.id, certificate: identity.certificate, back: pictures.color), pictures: pictures.files)
            }.value
            guard let controller = PKAddPassesViewController(pass: try Self.pass(from: data)) else { throw PassProblem.notAccepted("No sheet") }
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? data.write(to: file(for: card.id), options: .atomic)
            offer = Offer(id: card.id, controller: controller)
        } catch { failure = Failure(card: card.id, problem: Problem(error)) }
    }

    /// iOS checks everything here already: the signature, who made it, and what it says about itself.
    private static func pass(from data: Data) throws -> PKPass {
        do { return try PKPass(data: data) } catch let error as NSError {
            let words = "\(error.domain) \(error.code) \(error.userInfo)"
            // 3 is for signatures that don't lead to Apple.
            throw error.domain == "PKPassKitErrorDomain" && error.code == 3 ? PassProblem.notTrusted(words) : PassProblem.notAccepted(words)
        }
    }

    func forget(_ card: String) {
        try? FileManager.default.removeItem(at: file(for: card))
        added[card] = nil
        if failure?.card == card { failure = nil }
    }

    private func file(for card: String) -> URL { folder.appending(path: card + ".pkpass") }
}
