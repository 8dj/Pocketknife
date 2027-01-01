import Foundation

struct SavedLayout: Identifiable {
    let id: UUID
    var name: String
    let date: Date
    let layout: HomeLayout
}

/// Each layout is a file of its own, so a damaged one doesn't take the others with it.
struct SavedLayouts {
    var folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Layouts")

    /// Newest first.
    func all() -> [SavedLayout] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.compactMap { file in
            guard let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent), let data = try? Data(contentsOf: file),
                  let values = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                  let name = values["name"] as? String, let date = values["date"] as? Date, let layout = HomeLayout(values["layout"]) else { return nil }
            return SavedLayout(id: id, name: name, date: date, layout: layout)
        }
        .sorted { $0.date > $1.date }
    }

    @discardableResult
    func save(_ layout: HomeLayout, name: String, at date: Date = Date(), id: UUID = UUID()) throws -> SavedLayout {
        let values: [String: Any] = ["name": name, "date": date, "layout": layout.lists]
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0).write(to: file(id), options: .atomic)
        return SavedLayout(id: id, name: name, date: date, layout: layout)
    }

    func rename(_ saved: SavedLayout, to name: String) throws { try save(saved.layout, name: name, at: saved.date, id: saved.id) }

    func delete(_ saved: SavedLayout) { try? FileManager.default.removeItem(at: file(saved.id)) }

    private func file(_ id: UUID) -> URL { folder.appendingPathComponent("\(id.uuidString).plist") }
}
