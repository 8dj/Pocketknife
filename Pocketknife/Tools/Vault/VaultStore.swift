import CryptoKit
import Foundation
import UniformTypeIdentifiers

struct VaultItem: Codable, Identifiable, Equatable {
    let id: UUID
    let name: String
    let type: String
    let size: Int64
    let added: Date
    let thumbnail: Data?

    var contentType: UTType { UTType(type) ?? .data }
    var isMovie: Bool { contentType.conforms(to: .movie) }
    var isPicture: Bool { contentType.conforms(to: .image) }
}

/// An open vault. On the disk, each item is a locked file and a locked card with its name and small picture.
struct VaultStore {
    let folder: URL
    let key: SymmetricKey

    // MARK: - The vault itself

    static let standardFolder = URL.applicationSupportDirectory.appending(path: "Vault", directoryHint: .isDirectory)
    private static let envelopeName = "key.json"

    static func exists(in folder: URL) -> Bool { FileManager.default.fileExists(atPath: folder.appending(path: envelopeName).path) }

    static func create(in folder: URL, password: String) throws -> VaultStore {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // The app promises that it stays on this iPhone.
        var folder = folder, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        let store = VaultStore(folder: folder, key: SymmetricKey(size: .bits256))
        try store.setPassword(password)
        return store
    }

    static func open(_ folder: URL, password: String) throws -> VaultStore {
        let envelope = try JSONDecoder().decode(KeyEnvelope.self, from: Data(contentsOf: folder.appending(path: envelopeName)))
        return VaultStore(folder: folder, key: try envelope.open(password: password))
    }

    func setPassword(_ password: String) throws {
        try JSONEncoder().encode(KeyEnvelope(key, password: password))
            .write(to: folder.appending(path: Self.envelopeName), options: [.atomic, .completeFileProtection])
    }

    // MARK: - What is in it

    /// Newest first. Cards that don't open belong to another key, and are left alone.
    func items() -> [VaultItem] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let cards = files.filter { $0.pathExtension == "card" }
        // A file without a card is what an interrupted import leaves behind. A new one may be an import that is still
        // going on, in a vault that was locked and opened again, and that one has to stay.
        let known = Set(cards.map { $0.deletingPathExtension().lastPathComponent })
        for file in files where file.pathExtension == "file" && !known.contains(file.deletingPathExtension().lastPathComponent) {
            let changed = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            if let changed, changed.timeIntervalSinceNow < -86_400 { try? FileManager.default.removeItem(at: file) }
        }
        return cards.compactMap(card).sorted { ($0.added, $0.name) > ($1.added, $1.name) }
    }

    private func card(at url: URL) -> VaultItem? {
        let name = Data(url.deletingPathExtension().lastPathComponent.utf8)
        guard let data = try? Data(contentsOf: url), let box = try? AES.GCM.SealedBox(combined: data),
              let plain = try? AES.GCM.open(box, using: key, authenticating: name) else { return nil }
        return try? JSONDecoder().decode(VaultItem.self, from: plain)
    }

    /// Only returns once the locked file was opened again and is the same as the original.
    func add(_ file: URL, thumbnail: Data?, at date: Date = .now) throws -> VaultItem {
        let values = try file.resourceValues(forKeys: [.fileSizeKey, .contentTypeKey])
        let item = VaultItem(
            id: UUID(), name: file.lastPathComponent, type: (values.contentType ?? .data).identifier,
            size: Int64(values.fileSize ?? 0), added: date, thumbnail: thumbnail
        )
        do {
            let before = try SealedFile.seal(file, to: url(of: item, "file"), name: item.id.uuidString, key: key)
            var after = SHA256()
            try read(item) { after.update(data: $0) }
            guard before == Data(after.finalize()) else { throw VaultError.damaged }
            guard let card = try AES.GCM.seal(JSONEncoder().encode(item), using: key, authenticating: Data(item.id.uuidString.utf8)).combined else {
                throw VaultError.damaged
            }
            try card.write(to: url(of: item, "card"), options: [.atomic, .completeFileProtection])
            // Originals may be deleted after this, so nothing is taken for granted.
            guard self.card(at: url(of: item, "card")) == item, FileManager.default.fileExists(atPath: url(of: item, "file").path) else { throw VaultError.damaged }
        } catch {
            delete(item)
            throw error
        }
        return item
    }

    func read(_ item: VaultItem, each: (Data) throws -> Void) throws {
        try SealedFile.open(url(of: item, "file"), name: item.id.uuidString, key: key, each: each)
    }

    func delete(_ item: VaultItem) {
        // The card goes first, so nothing is ever listed without its file.
        try? FileManager.default.removeItem(at: url(of: item, "card"))
        try? FileManager.default.removeItem(at: url(of: item, "file"))
    }

    private func url(of item: VaultItem, _ kind: String) -> URL { folder.appending(path: "\(item.id.uuidString).\(kind)") }

    // MARK: - Looking at something

    /// iOS can only show and share real files, so an open copy exists while it does.
    private static let openCopies = URL.temporaryDirectory.appending(path: "OpenVaultCopies", directoryHint: .isDirectory)

    func openCopy(of item: VaultItem) throws -> URL {
        let folder = Self.openCopies.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let copy = folder.appending(path: item.name)
        do {
            try Data().write(to: copy, options: .completeFileProtection)
            let output = try FileHandle(forWritingTo: copy)
            defer { try? output.close() }
            try read(item) { try output.write(contentsOf: $0) }
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
        return copy
    }

    static func removeOpenCopies() { try? FileManager.default.removeItem(at: openCopies) }
}
