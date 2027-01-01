import Foundation
import UniformTypeIdentifiers

/// A file someone picked, what it says about them, and a copy that says nothing.
struct FileCleaner {
    enum Kind: Equatable { case picture, pdf, media, mp3, office }

    let url: URL
    let kind: Kind

    /// Nil for files that can't be cleaned.
    init?(url: URL) {
        let type = UTType(filenameExtension: url.pathExtension) ?? .data
        if OfficeCleaner.extensions.contains(url.pathExtension.lowercased()) {
            kind = .office
        } else if type.conforms(to: .mp3) {
            kind = .mp3
        } else if type.conforms(to: .image) {
            kind = .picture
        } else if type.conforms(to: .pdf) {
            kind = .pdf
        } else if type.conforms(to: .audiovisualContent) {
            kind = .media
        } else {
            return nil
        }
        self.url = url
    }

    static let types: [UTType] = [.image, .pdf, .audiovisualContent] + OfficeCleaner.extensions.sorted().compactMap { UTType(filenameExtension: $0) }

    func details() async throws -> [HiddenDetail] {
        switch kind {
        case .picture: return try ImageCleaner.details(of: Data(contentsOf: url, options: .mappedIfSafe))
        case .pdf: return try PDFCleaner.details(of: Data(contentsOf: url, options: .mappedIfSafe))
        case .office: return try OfficeCleaner.details(of: Data(contentsOf: url, options: .mappedIfSafe))
        case .media, .mp3: return try await MediaCleaner.details(of: url)
        }
    }

    /// Writes the clean copy into a folder of its own and returns where it is. The name stays the same.
    func cleanCopy() async throws -> URL {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let destination = folder.appending(path: url.lastPathComponent)
        switch kind {
        case .picture: try ImageCleaner.clean(Data(contentsOf: url)).write(to: destination)
        case .pdf: try PDFCleaner.clean(Data(contentsOf: url)).write(to: destination)
        case .office:
            let clean = try OfficeCleaner.clean(Data(contentsOf: url)) { try? ImageCleaner.clean($0) }
            guard try OfficeCleaner.details(of: clean).isEmpty else { throw CleaningError.incomplete }
            try clean.write(to: destination)
        case .mp3:
            try MP3Cleaner.clean(Data(contentsOf: url)).write(to: destination)
            guard try await MediaCleaner.details(of: destination).isEmpty else { throw CleaningError.incomplete }
        case .media: try await MediaCleaner.clean(url, to: destination)
        }
        return destination
    }
}
