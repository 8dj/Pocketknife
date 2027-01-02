import Foundation

/// A pass the way Wallet wants it: a zip file with a description and pictures, a list of them, and a signature for that list.
struct PassFile {
    /// What the signature is made with.
    struct Tools {
        let listing: (Data) -> Data
        let digest: (Data) -> Data
        let sign: (Data) throws -> Data
        var isElliptic = false
    }

    let certificate: PassCertificate
    /// Apple's own certificate that stands behind it.
    let parent: Data
    let tools: Tools

    /// `id` stays the same when a card is added again, so that Wallet doesn't show it twice.
    /// Colors are only seen where the picture isn't.
    static func description(id: String, certificate: PassCertificate, back: PassColor) -> [String: Any] {
        [
            "formatVersion": 1, "passTypeIdentifier": certificate.passType, "teamIdentifier": certificate.team, "serialNumber": id,
            "organizationName": "Pocketknife", "description": "A card from Pocketknife",
            "backgroundColor": back.text, "foregroundColor": back.contrast.text, "labelColor": back.contrast.text,
            // From iOS 27 on the picture fills the whole card. Before that it is a wide strip across it.
            "posterGeneric": [String: Any](), "storeCard": [String: Any](), "suppressHeaderDarkening": true
        ]
    }

    func make(description: [String: Any], pictures: [String: Data], at date: Date = .now) throws -> Data {
        var files = pictures
        files["pass.json"] = try JSONSerialization.data(withJSONObject: description, options: .sortedKeys)
        let list = files.mapValues { tools.listing($0).map { String(format: "%02x", $0) }.joined() }
        let manifest = try JSONSerialization.data(withJSONObject: list, options: .sortedKeys)
        files["manifest.json"] = manifest
        files["signature"] = try signature(under: manifest, at: date)
        return ZipArchive(files: files.sorted { $0.key < $1.key }.map { (name: $0.key, content: $0.value) }).data()
    }

    /// A signature that doesn't bring along what it is for. The date is one of the things iOS insists on.
    func signature(under text: Data, at date: Date) throws -> Data {
        let sha256 = DER.list(DER.name("2.16.840.1.101.3.4.2.1"), DER.nothing), plain = DER.name("1.2.840.113549.1.7.1")
        func attribute(_ name: String, _ value: Data) -> Data { DER.list(DER.name(name), DER.set([value])) }
        let attributes = [
            attribute("1.2.840.113549.1.9.3", plain),
            attribute("1.2.840.113549.1.9.4", DER.value(DER.Kind.bytes, tools.digest(text))),
            attribute("1.2.840.113549.1.9.5", DER.date(date))
        ]
        let signer = DER.list(
            DER.number(1),
            DER.list(certificate.issuer, certificate.serialNumber),
            sha256,
            DER.set(attributes, kind: DER.Kind.first),
            tools.isElliptic ? DER.list(DER.name("1.2.840.10045.4.3.2")) : DER.list(DER.name("1.2.840.113549.1.1.1"), DER.nothing),
            DER.value(DER.Kind.bytes, try tools.sign(DER.set(attributes)))
        )
        let content = DER.list(DER.number(1), DER.set([sha256]), DER.list(plain), DER.set([certificate.data, parent], kind: DER.Kind.first), DER.set([signer]))
        return DER.list(DER.name("1.2.840.113549.1.7.2"), DER.value(DER.Kind.first, content))
    }
}

struct PassColor: Equatable {
    var red: Int, green: Int, blue: Int

    var text: String { "rgb(\(red),\(green),\(blue))" }

    /// Black on light cards, white on dark ones.
    var contrast: PassColor {
        let light = (299 * red + 587 * green + 114 * blue) / 1_000
        return light > 150 ? PassColor(red: 0, green: 0, blue: 0) : PassColor(red: 255, green: 255, blue: 255)
    }
}
