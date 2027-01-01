import AppIntents
import SwiftUI

/// Pictures in the shape of a card. Each is a file of its own, the newest first.
@MainActor
final class CardsModel: ObservableObject {
    static let shared = CardsModel()

    struct Card: Identifiable, Equatable {
        let id: String
        let picture: UIImage

        /// Tall pictures make a card that stands.
        var isTall: Bool { picture.size.height > picture.size.width * 1.05 }

        static func == (one: Card, other: Card) -> Bool { one.id == other.id }
    }

    @Published private(set) var cards: [Card] = []
    /// The one that fills the screen.
    @Published var shown: Card?
    @Published var problem: String?
    private let folder: URL

    init(folder: URL = .applicationSupportDirectory.appending(path: "Cards", directoryHint: .isDirectory)) {
        self.folder = folder
        load()
    }

    private func load() {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        // The names begin with the time.
        cards = files.sorted { $0.lastPathComponent > $1.lastPathComponent }.compactMap { file in
            UIImage(contentsOfFile: file.path).map { Card(id: file.lastPathComponent, picture: $0) }
        }
    }

    func add(_ data: Data) {
        problem = nil
        guard let picture = UIImage(data: data).flatMap(Self.fitting), let jpeg = picture.jpegData(compressionQuality: 0.92) else {
            problem = "This picture can’t be opened."
            return
        }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let name = String(format: "%014.0f-%@.jpg", Date.now.timeIntervalSince1970 * 1000, String(UUID().uuidString.prefix(8)))
            try jpeg.write(to: folder.appending(path: name), options: .atomic)
            load()
        } catch { problem = error.localizedDescription }
    }

    func delete(_ card: Card) {
        try? FileManager.default.removeItem(at: folder.appending(path: card.id))
        cards.removeAll { $0.id == card.id }
    }

    /// For shortcuts and links: the one that was shown last, or else the newest.
    func showFavorite() {
        let last = UserDefaults.standard.string(forKey: "lastCard")
        shown = cards.first { $0.id == last } ?? cards.first
    }

    func show(_ card: Card) {
        UserDefaults.standard.set(card.id, forKey: "lastCard")
        shown = card
    }

    /// Upright, without transparency, and no bigger than any screen needs.
    private static func fitting(_ picture: UIImage) -> UIImage? {
        guard picture.size.width > 0, picture.size.height > 0 else { return nil }
        let scale = min(1, 2_000 / max(picture.size.width * picture.scale, picture.size.height * picture.scale))
        let size = CGSize(width: picture.size.width * picture.scale * scale, height: picture.size.height * picture.scale * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            picture.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}

/// Shows up in Shortcuts by itself. From there it works with a tap on the back, the Action button and the Lock Screen.
struct ShowCardIntent: AppIntent {
    static let title: LocalizedStringResource = "Show my card"
    static let description = IntentDescription("Opens your card from Pocketknife in full size.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        CardsModel.shared.showFavorite()
        return .result()
    }
}

struct PocketknifeShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ShowCardIntent(), phrases: ["Show my card in \(.applicationName)"], shortTitle: "Show my card", systemImageName: "creditcard")
    }
}
