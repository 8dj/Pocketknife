import CommonCrypto
import CryptoKit
import LocalAuthentication

/// The vault's key, locked with the password. This is what is written to the disk.
struct KeyEnvelope: Codable {
    private let salt: Data
    private let rounds: UInt32
    private let sealed: Data

    /// Many rounds make guessing slow. This many take an iPhone about a third of a second.
    init(_ key: SymmetricKey, password: String, rounds: UInt32 = 600_000) throws {
        salt = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        self.rounds = rounds
        let box = try AES.GCM.seal(key.withUnsafeBytes { Data($0) }, using: Self.passwordKey(password, salt: salt, rounds: rounds))
        guard let combined = box.combined else { throw VaultError.damaged }
        sealed = combined
    }

    func open(password: String) throws -> SymmetricKey {
        let passwordKey = try Self.passwordKey(password, salt: salt, rounds: rounds)
        guard let box = try? AES.GCM.SealedBox(combined: sealed) else { throw VaultError.damaged }
        guard let key = try? AES.GCM.open(box, using: passwordKey) else { throw VaultError.wrongPassword }
        return SymmetricKey(data: key)
    }

    private static func passwordKey(_ password: String, salt: Data, rounds: UInt32) throws -> SymmetricKey {
        // The same letter can be written in two ways. Keyboards don't agree on which.
        let letters = Array(password.precomposedStringWithCanonicalMapping.utf8).map { CChar(bitPattern: $0) }
        var key = [UInt8](repeating: 0, count: 32)
        let status = salt.withUnsafeBytes { salt in
            CCKeyDerivationPBKDF(
                CCPBKDFAlgorithm(kCCPBKDF2), letters, letters.count, salt.bindMemory(to: UInt8.self).baseAddress, salt.count,
                CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), rounds, &key, key.count
            )
        }
        guard status == kCCSuccess else { throw VaultError.damaged }
        return SymmetricKey(data: key)
    }
}

/// Where the same key waits for Face ID. Apps that are signed again with another account lose it, so the envelope stays the way in.
struct VaultKeychain {
    var service = "com.8dj.pocketknife.vault"

    private var item: [CFString: Any] { [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: "key"] }

    /// Only the faces known right now open it. After a new one is added in Settings, the password has to.
    @discardableResult
    func save(_ key: SymmetricKey) -> Bool {
        delete()
        guard let access = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, .biometryCurrentSet, nil) else { return false }
        var item = self.item
        item[kSecValueData] = key.withUnsafeBytes { Data($0) }
        item[kSecAttrAccessControl] = access
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    func delete() { SecItemDelete(item as CFDictionary) }

    /// Looks without showing Face ID.
    var hasKey: Bool {
        let quiet = LAContext()
        quiet.interactionNotAllowed = true
        var question = item
        question[kSecUseAuthenticationContext] = quiet
        return [errSecSuccess, errSecInteractionNotAllowed].contains(SecItemCopyMatching(question as CFDictionary, nil))
    }

    /// Shows Face ID and waits for it, so never on the main thread. Nothing comes back after Cancel.
    func load() throws -> SymmetricKey? {
        let context = LAContext()
        context.localizedReason = "Open your vault"
        var question = item
        question[kSecReturnData] = true
        question[kSecUseAuthenticationContext] = context
        var answer: CFTypeRef?
        switch SecItemCopyMatching(question as CFDictionary, &answer) {
        case errSecSuccess: return (answer as? Data).map { SymmetricKey(data: $0) }
        case errSecUserCanceled: return nil
        default: throw VaultError.notRecognized
        }
    }
}
