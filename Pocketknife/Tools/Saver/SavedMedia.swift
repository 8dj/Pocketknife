import Foundation

/// Something that was saved. Photos has it, and a copy stays here for sharing.
struct SavedMedia: Codable, Identifiable, Equatable {
    let id: UUID
    let title: String
    let detail: String
    let file: String
    let size: Int64
    let isSound: Bool
}

/// The newest things that were saved, with their files.
struct SavedMediaShelf {
    var folder = URL.applicationSupportDirectory.appending(path: "Downloads", directoryHint: .isDirectory)
    /// Older copies are thrown away. The ones in Photos stay.
    var limit = 20

    private var index: URL { folder.appending(path: "index.json") }

    func all() -> [SavedMedia] { (try? Data(contentsOf: index)).flatMap { try? JSONDecoder().decode([SavedMedia].self, from: $0) } ?? [] }

    func url(of media: SavedMedia) -> URL { folder.appending(path: media.id.uuidString).appending(path: media.file) }

    /// Takes the file over.
    func add(_ file: URL, title: String, detail: String, isSound: Bool) throws -> [SavedMedia] {
        let size = Int64((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        let media = SavedMedia(id: UUID(), title: title, detail: detail, file: file.lastPathComponent, size: size, isSound: isSound)
        let place = url(of: media)
        try FileManager.default.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true)
        var folder = folder, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
        try FileManager.default.moveItem(at: file, to: place)
        var list = [media] + all()
        for old in list.dropFirst(limit) { remove(old) }
        list = Array(list.prefix(limit))
        try JSONEncoder().encode(list).write(to: index, options: .atomic)
        return list
    }

    func delete(_ media: SavedMedia) -> [SavedMedia] {
        remove(media)
        let list = all().filter { $0.id != media.id }
        try? JSONEncoder().encode(list).write(to: index, options: .atomic)
        return list
    }

    private func remove(_ media: SavedMedia) { try? FileManager.default.removeItem(at: folder.appending(path: media.id.uuidString)) }
}
