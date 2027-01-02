import CryptoKit
import Foundation
import Security

/// The certificate for Wallet with the secret key that belongs to it.
struct WalletIdentity {
    let certificate: PassCertificate
    /// Apple's certificate that stands behind it.
    let parent: Data
    fileprivate let key: SecKey
    fileprivate let isElliptic: Bool

    fileprivate init(certificate: PassCertificate, key: SecKey, chain: [Data] = []) {
        self.certificate = certificate
        self.key = key
        isElliptic = SecKeyIsAlgorithmSupported(key, .sign, .ecdsaSignatureMessageX962SHA256)
        parent = (chain + [Self.apple]).first { CertificateParts(file: $0)?.owner.whole == certificate.issuer } ?? Self.apple
    }

    /// The one Apple makes these certificates with. It's public, from apple.com/certificateauthority.
    static let apple: Data = {
        guard let file = Bundle.main.url(forResource: "AppleWWDRCAG4", withExtension: "cer"), let data = try? Data(contentsOf: file) else {
            assertionFailure("Apple’s certificate is missing")
            return Data()
        }
        return data
    }()

    func pass(description: [String: Any], pictures: [String: Data]) throws -> Data {
        let tools = PassFile.Tools(
            listing: { Data(Insecure.SHA1.hash(data: $0)) },
            digest: { Data(SHA256.hash(data: $0)) },
            sign: { try Self.sign($0, with: key, isElliptic: isElliptic) },
            isElliptic: isElliptic
        )
        return try PassFile(certificate: certificate, parent: parent, tools: tools).make(description: description, pictures: pictures)
    }

    fileprivate static func sign(_ text: Data, with key: SecKey, isElliptic: Bool = false) throws -> Data {
        var problem: Unmanaged<CFError>?
        let method: SecKeyAlgorithm = isElliptic ? .ecdsaSignatureMessageX962SHA256 : .rsaSignatureMessagePKCS1v15SHA256
        guard let signature = SecKeyCreateSignature(key, method, text as CFData, &problem) else { throw PassProblem.notSigned(words(problem)) }
        return signature as Data
    }

    fileprivate static func words(_ problem: Unmanaged<CFError>?) -> String { problem.map { String(describing: $0.takeRetainedValue()) } ?? "No reason" }
}

/// Keeps the certificate and its key in the keychain, and makes the request for a new one.
struct WalletKeychain {
    var service = "com.8dj.pocketknife.wallet"

    // MARK: - The request

    /// Always the same key until its certificate is there, so that an answer from Apple isn't lost by asking again.
    func request() throws -> Data {
        let key = try waitingKey() ?? makeKey()
        return try PassRequest.file(for: Self.publicHalf(of: key)) { try WalletIdentity.sign($0, with: key) }
    }

    private func waitingKey() throws -> SecKey? { try read("request").map { try Self.key(from: $0, isElliptic: false) } }

    private func makeKey() throws -> SecKey {
        var problem: Unmanaged<CFError>?
        // The only kind Apple takes for this.
        guard let key = SecKeyCreateRandomKey([kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeySizeInBits: 2_048] as CFDictionary, &problem) else {
            throw PassProblem.noKey(WalletIdentity.words(problem))
        }
        try write(try Self.content(of: key), as: "request")
        return key
    }

    // MARK: - The certificate

    /// A .cer file with the answer to the request, or a .p12 file that brings its own key.
    func open(_ file: Data, password: String = "") throws -> WalletIdentity {
        let identity: WalletIdentity
        if CertificateParts(file: file) != nil {
            let certificate = try PassCertificate(file: file)
            guard let key = try waitingKey(), try PassRequest.publicKey(from: Self.publicHalf(of: key)) == certificate.publicKey else { throw PassProblem.otherKey }
            identity = WalletIdentity(certificate: certificate, key: key)
        } else {
            identity = try Self.unpack(file, password: password)
        }
        try identity.certificate.check()
        return identity
    }

    private static func unpack(_ file: Data, password: String) throws -> WalletIdentity {
        // Everything else would also come back as a wrong password.
        guard let start = file.first, start == DER.Kind.list else { throw PassProblem.noCertificate }
        var items: CFArray?
        let status = SecPKCS12Import(file as CFData, [kSecImportExportPassphrase: password] as CFDictionary, &items)
        if status == errSecAuthFailed || status == errSecPkcs12VerifyFailure { throw PassProblem.wrongPassword }
        guard status == errSecSuccess, let found = items as? [[String: Any]], !found.isEmpty else { throw status == errSecDecode ? PassProblem.noCertificate : PassProblem.lockedFile(Int(status)) }
        var problem = PassProblem.noCertificate
        for item in found {
            guard let pair = item[kSecImportItemIdentity as String].map({ $0 as CFTypeRef }), CFGetTypeID(pair) == SecIdentityGetTypeID() else { continue }
            let identity = pair as! SecIdentity
            var foundCertificate: SecCertificate?
            var foundKey: SecKey?
            SecIdentityCopyCertificate(identity, &foundCertificate)
            SecIdentityCopyPrivateKey(identity, &foundKey)
            guard let certificate = foundCertificate, let key = foundKey else { continue }
            let chain = (item[kSecImportItemCertChain as String] as? [SecCertificate] ?? []).map { SecCertificateCopyData($0) as Data }
            do {
                return WalletIdentity(certificate: try PassCertificate(file: SecCertificateCopyData(certificate) as Data), key: key, chain: chain)
            } catch let reason as PassProblem {
                // There may be another one in the file.
                problem = reason
            }
        }
        throw problem
    }

    private struct Kept: Codable { let certificate: Data, parent: Data, key: Data, isElliptic: Bool }

    func save(_ identity: WalletIdentity) throws {
        let kept = Kept(certificate: identity.certificate.data, parent: identity.parent, key: try Self.content(of: identity.key), isElliptic: identity.isElliptic)
        try write(try PropertyListEncoder().encode(kept), as: "certificate")
        delete("request")
    }

    func load() -> WalletIdentity? {
        guard let data = try? read("certificate"), let kept = try? PropertyListDecoder().decode(Kept.self, from: data),
              let certificate = try? PassCertificate(file: kept.certificate), let key = try? Self.key(from: kept.key, isElliptic: kept.isElliptic) else { return nil }
        return WalletIdentity(certificate: certificate, key: key, chain: [kept.parent])
    }

    func delete() { delete("certificate") }

    // MARK: - Keys as data

    private static func content(of key: SecKey) throws -> Data {
        var problem: Unmanaged<CFError>?
        guard let data = SecKeyCopyExternalRepresentation(key, &problem) else { throw PassProblem.noKey(WalletIdentity.words(problem)) }
        return data as Data
    }

    private static func publicHalf(of key: SecKey) throws -> Data {
        guard let half = SecKeyCopyPublicKey(key) else { throw PassProblem.noKey("No public half") }
        return try content(of: half)
    }

    private static func key(from data: Data, isElliptic: Bool) throws -> SecKey {
        var problem: Unmanaged<CFError>?
        let kind = [kSecAttrKeyType: isElliptic ? kSecAttrKeyTypeECSECPrimeRandom : kSecAttrKeyTypeRSA, kSecAttrKeyClass: kSecAttrKeyClassPrivate]
        guard let key = SecKeyCreateWithData(data as CFData, kind as CFDictionary, &problem) else { throw PassProblem.noKey(WalletIdentity.words(problem)) }
        return key
    }

    // MARK: - The keychain itself

    private func item(_ name: String) -> [CFString: Any] { [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: name] }

    private func read(_ name: String) throws -> Data? {
        var question = item(name)
        question[kSecReturnData] = true
        var answer: CFTypeRef?
        switch SecItemCopyMatching(question as CFDictionary, &answer) {
        case errSecSuccess: return answer as? Data
        case errSecItemNotFound: return nil
        case let status: throw PassProblem.notKept(Int(status))
        }
    }

    private func write(_ data: Data, as name: String) throws {
        delete(name)
        var item = item(name)
        item[kSecValueData] = data
        item[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlocked
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw PassProblem.notKept(Int(status)) }
    }

    private func delete(_ name: String) { SecItemDelete(item(name) as CFDictionary) }
}

#if targetEnvironment(simulator)
extension WalletIdentity {
    /// Signed by nobody but itself. The Simulator's Wallet doesn't mind, a real iPhone does.
    static func madeUp() throws -> WalletIdentity {
        guard let key = SecKeyCreateRandomKey([kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeySizeInBits: 2_048] as CFDictionary, nil),
              let half = SecKeyCopyPublicKey(key), let content = SecKeyCopyExternalRepresentation(half, nil) else { throw PassProblem.noKey("") }
        let owner = [("0.9.2342.19200300.100.1.1", "pass.com.8dj.pocketknife.test"), ("2.5.4.11", "TEST123456"), ("2.5.4.3", "Pocketknife test")].map { name, text in
            DER.set([DER.list(DER.name(name), DER.value(DER.Kind.text, Data(text.utf8)))])
        }
        let name = DER.value(DER.Kind.list, owner.reduce(Data(), +)), method = DER.list(DER.name("1.2.840.113549.1.1.11"), DER.nothing)
        let statement = DER.list(
            DER.value(DER.Kind.first, DER.number(2)), DER.number(1), method, name,
            DER.list(DER.date(.now.addingTimeInterval(-86_400)), DER.date(.now.addingTimeInterval(86_400 * 300))), name, PassRequest.publicKey(from: content as Data)
        )
        let certificate = DER.list(statement, method, DER.bits(try sign(statement, with: key)))
        return WalletIdentity(certificate: try PassCertificate(file: certificate), key: key, chain: [certificate])
    }
}
#endif
