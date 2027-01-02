import Foundation

/// What Apple wants to see before it makes a certificate: a public key, signed with the secret one that belongs to it.
enum PassRequest {
    static let fileName = "Pocketknife.certSigningRequest"

    /// `key` is the public half of an RSA key as iOS hands it out.
    static func file(for key: Data, sign: (Data) throws -> Data) rethrows -> Data {
        let owner = DER.list(DER.set([DER.list(DER.name("2.5.4.3"), DER.value(DER.Kind.text, Data("Pocketknife".utf8)))]))
        let content = DER.list(DER.number(0), owner, publicKey(from: key), DER.value(DER.Kind.first, Data()))
        let request = DER.list(content, DER.list(DER.name("1.2.840.113549.1.1.11"), DER.nothing), DER.bits(try sign(content)))
        let text = request.base64EncodedString(options: [.lineLength64Characters, .endLineWithLineFeed])
        return Data("-----BEGIN CERTIFICATE REQUEST-----\n\(text)\n-----END CERTIFICATE REQUEST-----\n".utf8)
    }

    /// The same key as certificates write it.
    static func publicKey(from key: Data) -> Data {
        DER.list(DER.list(DER.name("1.2.840.113549.1.1.1"), DER.nothing), DER.bits(key))
    }
}
