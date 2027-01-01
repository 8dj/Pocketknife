import CryptoKit
import SwiftUI

@MainActor
final class VaultModel: ObservableObject {
    enum Phase: Equatable { case new, locked, open }

    @Published private(set) var phase: Phase
    @Published private(set) var items: [VaultItem] = []
    /// What it is busy with.
    @Published private(set) var work: String?
    @Published var problem: String?
    @Published private(set) var opensWithFace: Bool
    private var store: VaultStore?
    /// Face ID comes up by itself once, and not again right after locking.
    private var isFirstTime = true
    private let folder: URL
    private let keychain: VaultKeychain

    init(folder: URL = VaultStore.standardFolder, keychain: VaultKeychain = VaultKeychain()) {
        self.folder = folder
        self.keychain = keychain
        phase = VaultStore.exists(in: folder) ? .locked : .new
        opensWithFace = keychain.hasKey
    }

    deinit { VaultStore.removeOpenCopies() }

    // MARK: - In and out

    func create(password: String) async {
        let folder = folder
        await open { try VaultStore.create(in: folder, password: password) }
    }

    func open(password: String) async {
        let folder = folder
        await open { try VaultStore.open(folder, password: password) }
    }

    func openWithFaceOnce() async {
        guard isFirstTime, opensWithFace else { return }
        isFirstTime = false
        await openWithFace()
    }

    func openWithFace() async {
        let folder = folder, keychain = keychain
        await open(saveKey: false) { try keychain.load().map { VaultStore(folder: folder, key: $0) } }
    }

    func lock() {
        store = nil
        items = []
        problem = nil
        if phase == .open { phase = .locked }
        VaultStore.removeOpenCopies()
    }

    func change(password: String) async {
        guard let store else { return }
        do { try await Self.away { try store.setPassword(password) } } catch { problem = error.localizedDescription }
    }

    private func open(saveKey: Bool = true, _ find: @escaping @Sendable () throws -> VaultStore?) async {
        guard work == nil else { return }
        work = "Opening…"
        problem = nil
        defer { work = nil }
        do {
            guard let (store, items) = try await Self.away({ try find().map { ($0, $0.items()) } }) else { return }
            if saveKey { opensWithFace = keychain.save(store.key) }
            self.store = store
            self.items = items
            isFirstTime = false
            phase = .open
        } catch {
            problem = error.localizedDescription
            opensWithFace = keychain.hasKey
        }
    }

    // MARK: - Items

    /// Returns which ones are safely inside.
    func add(_ files: [URL]) async -> [URL] {
        guard let store else { return [] }
        problem = nil
        // Leaving the app locks the vault. What is already on its way in still gets there.
        let background = UIApplication.shared.beginBackgroundTask(withName: "Vault")
        defer { work = nil; UIApplication.shared.endBackgroundTask(background) }
        var added: [URL] = []
        for (index, file) in files.enumerated() {
            work = files.count == 1 ? "Locking it in…" : "Locking in \(index + 1) of \(files.count)…"
            do {
                let thumbnail = await Thumbnail.jpeg(of: file)
                let item = try await Self.away { try store.add(file, thumbnail: thumbnail) }
                added.append(file)
                if phase == .open { items.insert(item, at: 0) }
            } catch { problem = "\(file.lastPathComponent) couldn’t be added. \(error.localizedDescription)" }
        }
        return added
    }

    func openCopy(of item: VaultItem) async -> URL? {
        guard let store, work == nil else { return nil }
        work = "Opening…"
        problem = nil
        defer { work = nil }
        do {
            let copy = try await Self.away { try store.openCopy(of: item) }
            // It may have been locked in the meantime.
            guard phase == .open else { VaultStore.removeOpenCopies(); return nil }
            return copy
        } catch {
            problem = error.localizedDescription
            return nil
        }
    }

    func delete(_ item: VaultItem) {
        store?.delete(item)
        items.removeAll { $0.id == item.id }
    }

    /// Face ID, slow passwords and big files must not hold up the screen.
    nonisolated private static func away<Value>(_ work: @escaping @Sendable () throws -> Value) async throws -> Value {
        try await withCheckedThrowingContinuation { answer in
            DispatchQueue.global(qos: .userInitiated).async { answer.resume(with: Result(catching: work)) }
        }
    }
}
