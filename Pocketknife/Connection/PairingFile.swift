import Foundation
import UniformTypeIdentifiers
import idevice

/// The file that proves this app is allowed to talk to the iPhone's developer services.
/// Based on StikDebug's PairingFileStore (AGPL-3.0).
enum PairingFile {
    static let types: [UTType] = [
        UTType(filenameExtension: "mobiledevicepairing", conformingTo: .data),
        UTType(filenameExtension: "mobiledevicepair", conformingTo: .data),
        .propertyList,
        .xml
    ].compactMap { $0 }

    static var url: URL {
        URL.applicationSupportDirectory.appending(path: "Pairing/pairing.plist")
    }

    static var exists: Bool { FileManager.default.fileExists(atPath: url.path) }

    enum ImportError: LocalizedError {
        case wrongKind

        var errorDescription: String? {
            "That isn’t the right kind of pairing file. In idevice_pair, choose Remote pairing (RPPairing), then try again."
        }
    }

    /// Checks a picked file before replacing the one that works.
    static func importFile(at source: URL) throws {
        let isScoped = source.startAccessingSecurityScopedResource()
        defer { if isScoped { source.stopAccessingSecurityScopedResource() } }
        try save(Data(contentsOf: source))
    }

    static func save(_ data: Data) throws {
        let folder = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let candidate = folder.appending(path: UUID().uuidString)
        try data.write(to: candidate, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        defer { try? FileManager.default.removeItem(at: candidate) }

        guard let handle = try? open(candidate) else { throw ImportError.wrongKind }
        rp_pairing_file_free(handle)

        if exists { try FileManager.default.removeItem(at: url) }
        try FileManager.default.moveItem(at: candidate, to: url)
    }

    /// The caller frees the handle with `rp_pairing_file_free`.
    static func open(_ file: URL = url) throws -> OpaquePointer {
        guard FileManager.default.fileExists(atPath: file.path) else {
            throw LinkError(.pairingFile, detail: "No pairing file")
        }
        var handle: OpaquePointer?
        if let error = file.path.withCString({ rp_pairing_file_read($0, &handle) }) {
            throw LinkError(.pairingFile, consuming: error)
        }
        guard let handle else { throw LinkError(.pairingFile, detail: "Empty pairing file") }
        return handle
    }
}
