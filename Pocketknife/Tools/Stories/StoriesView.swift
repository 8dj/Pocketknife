import AVKit
import SwiftUI

@MainActor
final class StoriesModel: ObservableObject {
    @Published private(set) var owners: [StoryOwner] = []
    @Published private(set) var stories: [Story] = []
    @Published private(set) var owner: StoryOwner?
    @Published private(set) var isLoading = false
    @Published private(set) var problem: String?

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        problem = nil
        defer { isLoading = false }
        do {
            owners = StoryFeed.owners(try await Self.ask("/api/v1/feed/reels_tray/"))
            if owners.isEmpty {
                owner = nil
                stories = []
                problem = "Nobody you follow has a story right now."
            } else if !owners.contains(where: { $0.id == owner?.id }) {
                // Nobody was open yet, or somebody from another account.
                await open(owners[0])
            }
        } catch { explain(error) }
    }

    func open(_ next: StoryOwner) async {
        owner = next
        stories = []
        problem = nil
        do {
            let found = StoryFeed.stories(try await Self.ask("/api/v1/feed/reels_media/?reel_ids=\(next.id)"), of: next.id)
            guard owner == next else { return }
            stories = found
            if found.isEmpty { problem = "This story is gone." }
        } catch { if owner == next { explain(error) } }
    }

    /// The next person with a story.
    func advance() async {
        guard let owner, let index = owners.firstIndex(of: owner), index + 1 < owners.count else { return }
        await open(owners[index + 1])
    }

    private func explain(_ error: Error) { if !Task.isCancelled { problem = error.localizedDescription } }

    private static func ask(_ path: String) async throws -> Loose {
        #if targetEnvironment(simulator)
        if SimulatedPhone.isOn { return SimulatedPhone.instagram(path) }
        #endif
        return try await InstagramSession.shared.ask(path)
    }
}

struct StoriesView: View {
    @StateObject private var model = StoriesModel()
    @ObservedObject private var session = InstagramSession.shared
    @State private var isLoggingIn = false
    @State private var isAskingToLogOut = false

    private var isIn: Bool {
        #if targetEnvironment(simulator)
        if SimulatedPhone.isOn { return true }
        #endif
        return session.isLoggedIn == true
    }

    var body: some View {
        ToolPage(title: "Stories", backLabel: "Back to Media saver") {
            if !isIn {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Watch without being seen").font(.title3.bold()).foregroundStyle(Theme.text)
                    Text("Log in on Instagram’s own page. Pocketknife never sees your password, and doesn’t tell Instagram which stories you watched.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondary)
                    Button("Log in to Instagram") { isLoggingIn = true }.buttonStyle(MainButtonStyle())
                }
                .padding(18)
                .card()
            } else {
                people
                if let problem = model.problem {
                    Label(problem, systemImage: "exclamationmark.circle.fill").foregroundStyle(Theme.warning).padding(.horizontal, 6).fixedSize(horizontal: false, vertical: true)
                }
                if let owner = model.owner, !model.stories.isEmpty {
                    StoryPlayer(owner: owner, stories: model.stories) { Task { await model.advance() } }.id(owner.id)
                } else if model.isLoading || model.owner != nil && model.problem == nil {
                    WaitingCard(text: "Looking for stories…")
                }
            }
            FinePrint("Instagram doesn’t like other apps doing this. It may ask you to confirm that it’s you, or lock your account for a while.")
        } buttons: {
            if isIn { GlassRoundButton(symbol: "rectangle.portrait.and.arrow.right", label: "Log out of Instagram") { isAskingToLogOut = true } }
        }
        .task { await session.check() }
        .task(id: isIn) { if isIn { await model.load() } }
        .sheet(isPresented: $isLoggingIn) { InstagramLogin() }
        .confirmationDialog("Log out of Instagram here?", isPresented: $isAskingToLogOut, titleVisibility: .visible) {
            Button("Log out", role: .destructive) { Task { await session.logOut() } }
        }
    }

    private var people: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                ForEach(model.owners) { owner in
                    Button { Task { await model.open(owner) } } label: {
                        VStack(spacing: 6) {
                            Face(url: owner.picture, size: 60)
                                .padding(4)
                                .overlay(Circle().strokeBorder(owner.isNew ? Theme.fill : Theme.chip, lineWidth: 3))
                            Text(owner.name).font(.caption).foregroundStyle(owner == model.owner ? Theme.text : Theme.secondary).lineLimit(1).frame(width: 72)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Story by \(owner.name)")
                }
            }
        }
        .scrollClipDisabled()
    }
}

private struct Face: View {
    let url: URL?
    let size: CGFloat

    var body: some View {
        AsyncImage(url: url) { $0.resizable().scaledToFill() } placeholder: { Theme.fill.opacity(0.35) }
            .frame(width: size, height: size)
            .clipShape(Circle())
            .accessibilityHidden(true)
    }
}

/// Plays one person's stories, one after another.
private struct StoryPlayer: View {
    let owner: StoryOwner
    let stories: [Story]
    let finish: () -> Void
    @State private var index = 0
    @State private var part = 0.0
    /// Going back from the first one starts it over.
    @State private var restarts = 0
    @State private var player: AVPlayer?
    @State private var isBroken = false
    /// By story, because saving one goes on while the next ones play.
    @State private var saves: [String: Saving] = [:]
    @State private var savedAt: Date?

    private enum Saving: Equatable { case busy, done, failed(String) }

    private var story: Story { stories[min(index, stories.count - 1)] }

    var body: some View {
        ZStack {
            Color.black
            if story.media.kind == .video {
                if let player { PlainPlayer(player: player) }
            } else {
                AsyncImage(url: story.media.main.url) { $0.resizable().scaledToFit() } placeholder: { ProgressView().tint(.white) }
            }
            HStack(spacing: 0) {
                Color.clear.contentShape(Rectangle()).onTapGesture { move(-1) }.accessibilityLabel("Previous story").accessibilityAddTraits(.isButton)
                Color.clear.contentShape(Rectangle()).onTapGesture { move(1) }.accessibilityLabel("Next story").accessibilityAddTraits(.isButton)
            }
            VStack(spacing: 12) {
                HStack(spacing: 4) {
                    ForEach(stories.indices, id: \.self) { place in
                        GeometryReader { space in
                            Capsule().fill(.white.opacity(0.3))
                            Capsule().fill(.white).frame(width: space.size.width * (place < index ? 1 : place == index ? part : 0))
                        }
                        .frame(height: 3)
                    }
                }
                .accessibilityHidden(true)
                HStack(spacing: 10) {
                    Face(url: owner.picture, size: 34)
                    Text(owner.name).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    Text(story.date, style: .relative).font(.footnote).foregroundStyle(.white.opacity(0.7))
                    Spacer(minLength: 0)
                    Label("Not seen", systemImage: "eye.slash").font(.caption.weight(.semibold)).foregroundStyle(.white).padding(.horizontal, 10).frame(minHeight: 28).background(.black.opacity(0.5), in: Capsule())
                }
                Spacer(minLength: 0)
                if let text = trouble { Text(text).font(.footnote).foregroundStyle(.white).multilineTextAlignment(.center) }
                Button(action: save) {
                    if saves[story.id] == .busy { ProgressView().tint(.white) } else { Text(saves[story.id] == .done ? "Saved to Photos" : "Save this story") }
                }
                .buttonStyle(MainButtonStyle())
                .disabled(saves[story.id] == .busy || saves[story.id] == .done)
            }
            .padding(14)
        }
        // As tall as fits below the faces, so the button is never behind the tab bar.
        .frame(maxWidth: .infinity)
        .containerRelativeFrame(.vertical) { height, _ in max(380, height - 176) }
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .task(id: [index, restarts]) { await play() }
        .onDisappear {
            player?.pause()
            BackgroundAudioManager.shared.takeSessionBack()
        }
    }

    private var trouble: String? {
        if case .failed(let text) = saves[story.id] { return text }
        return isBroken ? "This video didn’t load." : nil
    }

    private func play() async {
        part = 0
        isBroken = false
        savedAt = nil
        player?.pause()
        player = nil
        if story.media.kind == .video {
            try? AVAudioSession.sharedInstance().setCategory(.playback)
            let next = AVPlayer(url: story.media.main.url)
            player = next
            next.play()
        }
        var shown = 0.0, last = Date.now
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(50))
            if player?.currentItem?.status == .failed { return isBroken = true }
            // What is being saved stays until that is done, and a moment longer to say so.
            let isHeld = saves[story.id] == .busy || (savedAt?.timeIntervalSinceNow ?? -3) > -2
            if !isHeld { shown += Date.now.timeIntervalSince(last) }
            last = .now
            // A video that is still loading doesn't move on.
            let seconds = player.map { $0.currentTime().seconds } ?? shown
            part = min(1, max(part, seconds / story.seconds))
            if let player, player.timeControlStatus == .paused, seconds > 0.5, seconds > story.seconds - 0.4 { part = 1 }
            if part >= 1, !isHeld { return move(1) }
        }
    }

    private func move(_ step: Int) {
        if index + step >= stories.count { return finish() }
        if index + step < 0 { restarts += 1 } else { index += step }
    }

    private func save() {
        let story = story
        saves[story.id] = .busy
        Task {
            do {
                try await SaverModel.shared.keep(story.media, of: owner.name)
                saves[story.id] = .done
                if self.story.id == story.id { savedAt = .now }
            } catch { saves[story.id] = .failed(error.localizedDescription) }
        }
    }
}

/// A video without buttons on it.
private struct PlainPlayer: UIViewRepresentable {
    let player: AVPlayer

    final class Screen: UIView { override class var layerClass: AnyClass { AVPlayerLayer.self } }

    func makeUIView(context: Context) -> Screen {
        let view = Screen()
        (view.layer as? AVPlayerLayer)?.videoGravity = .resizeAspect
        return view
    }

    func updateUIView(_ view: Screen, context: Context) { (view.layer as? AVPlayerLayer)?.player = player }
}
