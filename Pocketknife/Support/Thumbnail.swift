import QuickLookThumbnailing
import UIKit

/// Small pictures of photos, videos and documents.
enum Thumbnail {
    static func image(of file: URL, size: CGSize) async -> UIImage? {
        let request = QLThumbnailGenerator.Request(fileAt: file, size: size, scale: 2, representationTypes: .thumbnail)
        return try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).uiImage
    }

    static func jpeg(of file: URL) async -> Data? {
        await image(of: file, size: CGSize(width: 180, height: 180))?.jpegData(compressionQuality: 0.7)
    }
}
