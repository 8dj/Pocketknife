import SwiftUI

@MainActor
final class SaverModel: ObservableObject {
    static let shared = SaverModel()

    enum Phase: Equatable {
        case idle
        case looking
        /// More than one quality to choose from.
        case asking(FoundMedia)
        /// From 0 to 1.
        case loading(Double, String)
        case done(String)
        case failed(String, needsLogin: Bool)
    }

    @Published private(set) var phase = Phase.idle
    @Published private(set) var saved: [SavedMedia]
    private let shelf = SavedMediaShelf()
    private var work: Task<Void, Never>?

    private init() { saved = shelf.all() }

    var isBusy: Bool {
        switch phase {
        case .looking, .loading: return true
        default: return false
        }
    }

    /// The quality that was chosen last, for the next time.
    static var favorite: String {
        get { UserDefaults.standard.string(forKey: "favoriteQuality") ?? "1080p" }
        set { UserDefaults.standard.set(newValue, forKey: "favoriteQuality") }
    }

    func look(at text: String) {
        guard !isBusy else { return }
        guard let link = MediaLink(in: text) else { return phase = .failed(SaverError.noLink.localizedDescription, needsLogin: false) }
        phase = .looking
        run {
            let found = try await Self.find(link)
            try Task.checkCancellation()
            if found.pieces.count == 1, found.pieces[0].count > 1 { self.phase = .asking(found) } else { try await self.load(found) { $0[0] } }
        }
    }

    func save(_ found: FoundMedia, as choice: MediaChoice) {
        Self.favorite = choice.title
        phase = .loading(0, "Saving…")
        run { try await self.load(found) { _ in choice } }
    }

    func cancel() {
        work?.cancel()
        phase = .idle
    }

    private func run(_ job: @escaping () async throws -> Void) {
        // One of its own, because a job that was cancelled may still be ending.
        let keepAwake = KeepAwake(required: true, usesLocation: false)
        keepAwake.hold()
        work = Task {
            do { try await job() } catch {
                if !Task.isCancelled {
                    var needsLogin = false
                    if case .needsLogin("Instagram") = error as? SaverError { needsLogin = true }
                    phase = .failed(error.localizedDescription, needsLogin: needsLogin)
                }
            }
            keepAwake.release()
        }
    }

    private func load(_ found: FoundMedia, choose: ([MediaChoice]) -> MediaChoice) async throws {
        let choices = found.pieces.map(choose), count = choices.count
        for (index, choice) in choices.enumerated() {
            let text = count == 1 ? "Saving…" : "Saving \(index + 1) of \(count)…"
            try Task.checkCancellation()
            phase = .loading(Double(index) / Double(count), text)
            let file = try await Self.get(choice, from: found) { part in
                Task { @MainActor in if case .loading = self.phase { self.phase = .loading((Double(index) + part) / Double(count), text) } }
            }
            try Task.checkCancellation()
            try await Self.addToPhotos(file, choice.kind)
            let detail = [found.site == .web ? found.author ?? "Web" : found.site.rawValue, ["Video", "Picture", "Audio"].contains(choice.title) ? nil : choice.title].compactMap { $0 }.joined(separator: " · ")
            saved = try shelf.add(file, title: count == 1 ? found.title : "\(found.title) (\(index + 1))", detail: detail, isSound: choice.kind == .sound)
        }
        try Task.checkCancellation()
        phase = .done(choices[0].kind == .sound ? "Saved. Photos can’t keep sound, so share it from here." : count == 1 ? "Saved to Photos" : "Saved all \(count) to Photos")
    }

    /// For stories, which have their own page.
    func keep(_ choice: MediaChoice, of owner: String) async throws {
        let found = FoundMedia(site: .instagram, title: "Story by @\(owner)", author: "@\(owner)", pieces: [[choice]], page: URL(string: "https://www.instagram.com/"))
        let file = try await Self.get(choice, from: found) { _ in }
        try await Self.addToPhotos(file, choice.kind)
        saved = try shelf.add(file, title: found.title, detail: "Instagram story", isSound: false)
    }

    func url(of media: SavedMedia) -> URL { shelf.url(of: media) }
    func delete(_ media: SavedMedia) { saved = shelf.delete(media) }

    private static func addToPhotos(_ file: URL, _ kind: MediaChoice.Kind) async throws {
        switch kind {
        case .video: try await PhotoSaver.save(video: file)
        case .picture: try await PhotoSaver.save(pictures: [Data(contentsOf: file)])
        case .sound: break
        }
    }

    private static func find(_ link: MediaLink) async throws -> FoundMedia {
        #if targetEnvironment(simulator)
        if SimulatedPhone.isOn { return try await SimulatedPhone.media(at: link) }
        #endif
        return try await MediaFinder.find(link)
    }

    private static func get(_ choice: MediaChoice, from found: FoundMedia, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        #if targetEnvironment(simulator)
        if SimulatedPhone.isOn { return try await SimulatedPhone.download(choice, progress: progress) }
        #endif
        return try await MediaDownload.get(choice, from: found, progress: progress)
    }
}
