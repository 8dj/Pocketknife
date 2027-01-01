import Photos
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// What was just locked in, where it came from.
enum Originals {
    case photos([String])
    case files([URL])

    enum Failure: LocalizedError {
        case notAllowed
        case notFound

        var errorDescription: String? {
            switch self {
            case .notAllowed: return "Pocketknife isn’t allowed to delete photos. You can delete them yourself in Photos."
            case .notFound: return "iOS didn’t let Pocketknife reach the originals. You can delete them yourself in Photos."
            }
        }
    }

    var question: String {
        switch self {
        case .photos(let ids): return ids.count == 1 ? "Delete the original from Photos?" : "Delete the \(ids.count) originals from Photos?"
        case .files(let urls): return urls.count == 1 ? "Delete the original file?" : "Delete the \(urls.count) original files?"
        }
    }

    func delete() async throws {
        switch self {
        case .photos(let ids):
            let answer = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
            guard answer == .authorized || answer == .limited else { throw Failure.notAllowed }
            let found = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
            guard found.count > 0 else { throw Failure.notFound }
            do {
                // iOS asks once more, and keeps them under Recently Deleted for a while.
                try await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest.deleteAssets(found) }
            } catch let error as PHPhotosError where error.code == .userCancelled { return }
            if found.count < ids.count { throw Failure.notFound }
        case .files(let urls):
            for url in urls {
                let isScoped = url.startAccessingSecurityScopedResource()
                defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
                var refused: NSError?, problem: Error?
                NSFileCoordinator().coordinate(writingItemAt: url, options: .forDeleting, error: &refused) { url in
                    do { try FileManager.default.removeItem(at: url) } catch { problem = error }
                }
                if let problem = refused ?? problem { throw problem }
            }
        }
    }
}

/// Everything that makes up one photo. A Live Photo is a picture and a short video.
enum PhotoOriginal {
    static func files(of item: PhotosPickerItem) async -> (urls: [URL], isComplete: Bool)? {
        let isLive = item.supportedContentTypes.contains { $0.conforms(to: .livePhoto) || $0.identifier == "com.apple.live-photo-bundle" }
        if isLive, let parts = try? await livePhoto(item), parts.count == 2 { return (parts, true) }
        guard let file = try? await item.loadTransferable(type: PickedFile.self) else { return nil }
        return ([file.url], !isLive)
    }

    private static func livePhoto(_ item: PhotosPickerItem) async throws -> [URL] {
        guard let photo = try await item.loadTransferable(type: PHLivePhoto.self) else { return [] }
        var files: [URL] = []
        for part in PHAssetResource.assetResources(for: photo) where part.type == .photo || part.type == .pairedVideo {
            let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = folder.appending(path: part.originalFilename)
            try await PHAssetResourceManager.default().writeData(for: part, toFile: file, options: nil)
            files.append(file)
        }
        return files
    }
}
