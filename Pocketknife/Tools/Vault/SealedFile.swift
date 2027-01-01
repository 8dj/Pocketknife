import CryptoKit
import Foundation

enum VaultError: LocalizedError {
    case wrongPassword
    case damaged
    case notRecognized

    var errorDescription: String? {
        switch self {
        case .wrongPassword: return "That isn’t the password."
        case .damaged: return "This file is damaged and can’t be opened."
        case .notRecognized: return "\(Biometry.name) didn’t recognize you. Your password works too."
        }
    }
}

/// Locks files in pieces, so a long video never has to fit into memory.
///
/// Every file has a key of its own, made from the vault's key and a random salt. The pieces are numbered and
/// the last one is marked, so moving, swapping or cutting off a piece makes opening fail.
enum SealedFile {
    static let pieceSize = 1 << 20
    private static let mark = Data("PKV1".utf8)
    private static let saltSize = 32
    private static let tagSize = 16

    /// Returns the fingerprint of what went in, to compare with what comes out.
    static func seal(_ source: URL, to target: URL, name: String, key: SymmetricKey) throws -> Data {
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        let salt = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        try (mark + salt).write(to: target, options: .completeFileProtection)
        let output = try FileHandle(forWritingTo: target)
        defer { try? output.close() }
        try output.seekToEnd()

        let ownKey = fileKey(from: key, salt: salt, name: name)
        var fingerprint = SHA256()
        try eachPiece(of: input, size: pieceSize) { piece, nonce in
            fingerprint.update(data: piece)
            let box = try AES.GCM.seal(piece, using: ownKey, nonce: nonce)
            try output.write(contentsOf: box.ciphertext + box.tag)
        }
        try output.synchronize()
        return Data(fingerprint.finalize())
    }

    static func open(_ source: URL, name: String, key: SymmetricKey, each: (Data) throws -> Void) throws {
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        let head = try input.piece(of: mark.count + saltSize)
        guard head.count == mark.count + saltSize, head.prefix(mark.count) == mark else { throw VaultError.damaged }
        let ownKey = fileKey(from: key, salt: Data(head.suffix(saltSize)), name: name)
        try eachPiece(of: input, size: pieceSize + tagSize) { piece, nonce in
            guard piece.count >= tagSize,
                  let box = try? AES.GCM.SealedBox(nonce: nonce, ciphertext: piece.dropLast(tagSize), tag: piece.suffix(tagSize)),
                  let plain = try? AES.GCM.open(box, using: ownKey) else { throw VaultError.damaged }
            try each(plain)
        }
    }

    private static func fileKey(from key: SymmetricKey, salt: Data, name: String) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: key, salt: salt, info: Data("vault file \(name)".utf8), outputByteCount: 32)
    }

    /// Reads one piece ahead, because the last one has to be known as such.
    private static func eachPiece(of input: FileHandle, size: Int, _ body: (Data, AES.GCM.Nonce) throws -> Void) throws {
        var piece = try input.piece(of: size), number: UInt64 = 0, isLast = false
        while !isLast {
            try autoreleasepool {
                let next = piece.count < size ? Data() : try input.piece(of: size)
                isLast = next.isEmpty
                let count = withUnsafeBytes(of: number.bigEndian) { Data($0) }
                try body(piece, AES.GCM.Nonce(data: Data(count: 3) + count + [isLast ? 1 : 0]))
                piece = next
                number += 1
            }
        }
    }
}

private extension FileHandle {
    /// Fewer bytes than asked for only at the end of the file.
    func piece(of size: Int) throws -> Data {
        var piece = Data()
        while piece.count < size, let more = try read(upToCount: size - piece.count), !more.isEmpty { piece += more }
        return piece
    }
}
