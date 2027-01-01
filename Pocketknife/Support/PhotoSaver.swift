import Photos

/// Puts pictures and videos into the Photos app. It can only add, never look around.
enum PhotoSaver {
    enum Failure: LocalizedError {
        case notAllowed

        var errorDescription: String? { "Pocketknife isn’t allowed to add to your photos. Turn it on in Settings, under Pocketknife." }
    }

    static func save(pictures: [Data]) async throws {
        try await add { for picture in pictures { PHAssetCreationRequest.forAsset().addResource(with: .photo, data: picture, options: nil) } }
    }

    static func save(video: URL) async throws {
        try await add { PHAssetCreationRequest.forAsset().addResource(with: .video, fileURL: video, options: nil) }
    }

    private static func add(_ changes: @escaping @Sendable () -> Void) async throws {
        let answer = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard answer == .authorized || answer == .limited else { throw Failure.notAllowed }
        try await PHPhotoLibrary.shared().performChanges(changes)
    }
}
