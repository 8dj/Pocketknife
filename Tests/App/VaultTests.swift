import CryptoKit
import XCTest
@testable import Pocketknife

final class VaultTests: XCTestCase {
    private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    private var vault: URL { folder.appending(path: "Vault", directoryHint: .isDirectory) }

    override func setUpWithError() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    // MARK: - Locked files

    func testEverySizeComesBackTheSame() throws {
        let key = SymmetricKey(size: .bits256), piece = SealedFile.pieceSize
        for size in [0, 1, piece - 1, piece, piece + 1, 3 * piece + 17] {
            let source = try file("plain", bytes(size)), locked = folder.appending(path: "locked")
            let fingerprint = try SealedFile.seal(source, to: locked, name: "a", key: key)
            XCTAssertEqual(try read(locked, name: "a", key: key), bytes(size), "\(size)")
            XCTAssertEqual(fingerprint, Data(SHA256.hash(data: bytes(size))))
        }
    }

    func testAnyChangeIsNoticed() throws {
        let key = SymmetricKey(size: .bits256), piece = SealedFile.pieceSize, sealedPiece = piece + 16, head = 36
        let locked = folder.appending(path: "locked")
        _ = try SealedFile.seal(file("plain", bytes(2 * piece + 100)), to: locked, name: "a", key: key)
        let good = try Data(contentsOf: locked)

        func assertRefused(_ data: Data, name: String = "a", key other: SymmetricKey? = nil, _ why: String) throws {
            try data.write(to: locked)
            XCTAssertThrowsError(try read(locked, name: name, key: other ?? key), why)
        }
        for place in [0, 10, head, head + piece + 3, good.count - 1] {
            var bad = good
            bad[place] ^= 1
            try assertRefused(bad, "One bit at \(place)")
        }
        try assertRefused(good.prefix(head + 2 * sealedPiece), "The end is missing")
        try assertRefused(good.prefix(head), "Only the head is left")
        try assertRefused(good.prefix(head + 5), "Too short")
        try assertRefused(good.prefix(head) + good.subdata(in: head + sealedPiece..<head + 2 * sealedPiece) + good.subdata(in: head..<head + sealedPiece) + good.suffix(116), "Two pieces traded places")
        try assertRefused(good, name: "b", "It belongs to another item")
        try assertRefused(good, key: SymmetricKey(size: .bits256), "Another key")
        try good.write(to: locked)
        XCTAssertEqual(try read(locked, name: "a", key: key).count, 2 * piece + 100)
    }

    // MARK: - Password

    func testOnlyTheRightPasswordOpensIt() throws {
        let key = SymmetricKey(size: .bits256)
        let envelope = try JSONDecoder().decode(KeyEnvelope.self, from: JSONEncoder().encode(KeyEnvelope(key, password: "caf\u{E9} na\u{EF}ve", rounds: 1000)))
        XCTAssertEqual(try envelope.open(password: "caf\u{E9} na\u{EF}ve"), key)
        XCTAssertEqual(try envelope.open(password: "cafe\u{301} nai\u{308}ve"), key, "The same letters, typed on another keyboard")
        for wrong in ["", "cafe naive", "caf\u{E9} na\u{EF}ve ", "Caf\u{E9} na\u{EF}ve"] {
            XCTAssertThrowsError(try envelope.open(password: wrong)) { XCTAssertEqual($0 as? VaultError, .wrongPassword) }
        }
    }

    // MARK: - Items

    func testItemsStayUntilDeleted() throws {
        let store = try VaultStore.create(in: vault, password: "open sesame")
        XCTAssertEqual(store.items(), [])
        let first = try store.add(file("Passport scan.pdf", Data("%PDF-1.4 a secret page".utf8)), thumbnail: nil, at: .init(timeIntervalSince1970: 1_000))
        let second = try store.add(file("Beach.jpg", bytes(2_000_000)), thumbnail: Data("small picture".utf8), at: .init(timeIntervalSince1970: 2_000))
        XCTAssertEqual(first.contentType, .pdf)
        XCTAssertTrue(second.isPicture)

        let again = try VaultStore.open(vault, password: "open sesame")
        XCTAssertEqual(again.items(), [second, first], "Newest first")
        let copy = try again.openCopy(of: second)
        XCTAssertEqual(copy.lastPathComponent, "Beach.jpg")
        XCTAssertEqual(try Data(contentsOf: copy), bytes(2_000_000))
        VaultStore.removeOpenCopies()
        XCTAssertFalse(FileManager.default.fileExists(atPath: copy.path))

        again.delete(second)
        XCTAssertEqual(again.items(), [first])
        XCTAssertEqual(try contents().count, 3, "Only the key, one card and one file should be left")
    }

    func testTheDiskSaysNothing() throws {
        let store = try VaultStore.create(in: vault, password: "open sesame")
        _ = try store.add(file("Passport scan.txt", Data("My number is 12345678".utf8)), thumbnail: Data("small picture".utf8))
        for name in try contents() {
            let data = try Data(contentsOf: vault.appending(path: name))
            for secret in ["Passport", "My number", "12345678", "small picture", "plain-text", "open sesame"] {
                XCTAssertNil(data.range(of: Data(secret.utf8)), "\(name) says \(secret)")
                XCTAssertFalse(name.contains(secret))
            }
        }
        XCTAssertEqual(try vault.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
    }

    func testAnInterruptedImportLeavesNothing() throws {
        let store = try VaultStore.create(in: vault, password: "open sesame")
        let item = try store.add(file("a.txt", bytes(10)), thumbnail: nil)
        let half = vault.appending(path: "\(UUID().uuidString).file")
        try Data("half".utf8).write(to: half)
        XCTAssertEqual(store.items(), [item])
        XCTAssertTrue(FileManager.default.fileExists(atPath: half.path), "An import that is still going on lost its file")
        try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(-90_000)], ofItemAtPath: half.path)
        XCTAssertEqual(store.items(), [item])
        XCTAssertEqual(try contents().count, 3, "The half file from yesterday is still there")
        XCTAssertThrowsError(try store.add(folder.appending(path: "missing.txt"), thumbnail: nil))
        XCTAssertEqual(try contents().count, 3)
    }

    func testChangingThePasswordKeepsEverything() throws {
        let store = try VaultStore.create(in: vault, password: "open sesame")
        let item = try store.add(file("a.txt", bytes(10)), thumbnail: nil)
        try store.setPassword("something else")
        XCTAssertThrowsError(try VaultStore.open(vault, password: "open sesame"))
        XCTAssertEqual(try VaultStore.open(vault, password: "something else").items(), [item])
    }

    // MARK: - The screen's side

    @MainActor
    func testLockingForgetsEverything() async throws {
        let keychain = VaultKeychain(service: "pocketknife-test-\(UUID().uuidString)")
        defer { keychain.delete() }
        let model = VaultModel(folder: vault, keychain: keychain)
        XCTAssertEqual(model.phase, .new)
        await model.create(password: "open sesame")
        XCTAssertEqual(model.phase, .open)
        let picture = try file("Note.txt", Data("hello".utf8))
        let added = await model.add([picture, folder.appending(path: "missing.txt")])
        XCTAssertEqual(added, [picture])
        XCTAssertNotNil(model.problem, "Nobody was told that one is missing")
        XCTAssertEqual(model.items.map(\.name), ["Note.txt"])

        model.lock()
        XCTAssertEqual(model.phase, .locked)
        XCTAssertEqual(model.items, [])
        let none = await model.add([picture])
        XCTAssertEqual(none, [], "A locked vault took something in")

        await model.open(password: "wrong")
        XCTAssertEqual(model.phase, .locked)
        XCTAssertEqual(model.problem, VaultError.wrongPassword.localizedDescription)
        await model.open(password: "open sesame")
        XCTAssertEqual(model.phase, .open)
        XCTAssertEqual(model.items.map(\.name), ["Note.txt"])
        XCTAssertNil(model.problem)
    }

    // MARK: - Helpers

    private func file(_ name: String, _ data: Data) throws -> URL {
        let url = folder.appending(path: name)
        try data.write(to: url)
        return url
    }

    private func bytes(_ count: Int) -> Data { Data((0..<count).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ $0 >> 8) }) }

    private func contents() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: vault.path) }

    private func read(_ url: URL, name: String, key: SymmetricKey) throws -> Data {
        var data = Data()
        try SealedFile.open(url, name: name, key: key) { data += $0 }
        return data
    }
}
