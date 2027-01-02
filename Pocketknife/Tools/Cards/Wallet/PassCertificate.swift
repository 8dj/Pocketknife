import Foundation

/// The parts of a certificate that are needed here.
struct CertificateParts {
    let data: Data
    let serialNumber: Data
    let issuer: Data
    let end: Date
    let owner: DER.Value
    let publicKey: Data

    /// Takes the file as Apple sends it, and the same thing as text.
    init?(file: Data) {
        data = Self.unwrapped(file)
        guard let certificate = DER.first(in: data), certificate.whole.count == data.count, certificate.kind == DER.Kind.list,
              let fields = certificate.parts?.first?.parts else { return nil }
        // The version is only there when it isn't the first.
        let rest = fields.first?.kind == DER.Kind.first ? Array(fields.dropFirst()) : fields
        guard rest.count > 5, rest[0].kind == DER.Kind.number, let dates = rest[3].parts, dates.count == 2, let end = DER.date(from: dates[1]) else { return nil }
        serialNumber = rest[0].whole
        issuer = rest[2].whole
        self.end = end
        owner = rest[4]
        publicKey = rest[5].whole
    }

    private static func unwrapped(_ file: Data) -> Data {
        let text = String(decoding: file, as: UTF8.self)
        guard let start = text.range(of: "-----BEGIN CERTIFICATE-----"), let end = text.range(of: "-----END", range: start.upperBound..<text.endIndex) else { return file }
        return Data(base64Encoded: String(text[start.upperBound..<end.lowerBound]), options: .ignoreUnknownCharacters) ?? file
    }

    /// What it says about its owner under one of the names of the list.
    func owner(_ name: String) -> String? {
        let name = DER.name(name)
        for entry in (owner.parts ?? []).flatMap({ $0.parts ?? [] }) {
            if let pair = entry.parts, pair.count == 2, pair[0].whole == name { return String(decoding: pair[1].content, as: UTF8.self) }
        }
        return nil
    }
}

/// The kind of certificate Wallet asks for.
struct PassCertificate: Equatable {
    let data: Data
    /// Every pass has to name these two, or iOS doesn't take it.
    let passType: String
    let team: String
    let end: Date
    /// With the serial number, this is how a signature says which certificate it belongs to.
    let issuer: Data
    let serialNumber: Data
    let publicKey: Data

    init(file: Data) throws {
        guard let parts = CertificateParts(file: file) else { throw PassProblem.noCertificate }
        guard let passType = parts.owner("0.9.2342.19200300.100.1.1"), passType.hasPrefix("pass."), let team = parts.owner("2.5.4.11") else {
            throw PassProblem.otherKind(parts.owner("2.5.4.3"))
        }
        data = parts.data
        self.passType = passType
        self.team = team
        end = parts.end
        issuer = parts.issuer
        serialNumber = parts.serialNumber
        publicKey = parts.publicKey
    }

    func check(at now: Date = .now) throws { if now > end { throw PassProblem.expired(end) } }
}

enum PassProblem: LocalizedError, Equatable {
    case noCertificate, otherKind(String?), expired(Date), otherKey, wrongPassword, lockedFile(Int), noKey(String), notKept(Int), notSigned(String), notTrusted(String), notAccepted(String)

    var errorDescription: String? {
        switch self {
        case .noCertificate: return "That isn’t a certificate. Open the .cer file from Apple, or a .p12 file."
        case .otherKind(let name):
            return (name.map { "“\($0)” is for something else." } ?? "This certificate is for something else.") + " Wallet needs a Pass Type ID Certificate."
        case .expired(let end): return "This certificate ended on \(DateFormatter.localizedString(from: end, dateStyle: .long, timeStyle: .none)). Get a new one from Apple."
        case .otherKey: return "This certificate belongs to another request. Use the request from this iPhone, and open the file Apple gives you for it."
        case .wrongPassword: return "That isn’t the password of this file."
        case .lockedFile: return "iOS can’t open this .p12 file."
        case .noKey: return "iOS couldn’t make a key."
        case .notKept: return "iOS couldn’t keep the certificate."
        case .notSigned: return "iOS couldn’t sign the card."
        case .notTrusted: return "Wallet doesn’t trust this certificate."
        case .notAccepted: return "Wallet didn’t take the card."
        }
    }
}
