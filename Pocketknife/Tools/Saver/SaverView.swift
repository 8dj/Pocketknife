import SwiftUI

struct SaverView: View {
    @ObservedObject private var model = SaverModel.shared
    @State private var text = ""
    @State private var quality: String?
    @State private var isLoggingIn = false
    @State private var shared: SavedMedia?
    @FocusState private var isTyping: Bool

    var body: some View {
        ToolPage(title: "Media saver") {
            field
            status
            NavigationLink { StoriesView() } label: {
                HStack(spacing: 14) {
                    ToolIcon(symbol: "circle.dashed", size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Stories").font(.body.weight(.semibold)).foregroundStyle(Theme.text)
                        Text("Watch on Instagram without being seen").font(.subheadline).foregroundStyle(Theme.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.secondary)
                }
                .padding(16)
                .card()
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if !model.saved.isEmpty {
                SectionLabel("Recent")
                VStack(spacing: 0) { ForEach(model.saved) { media in SettingsRow(isLast: media.id == model.saved.last?.id) { row(media) } } }.card()
            }
            FinePrint("Works with TikTok, Instagram, YouTube and most pages with a video or picture. Sites change often, so one may stop working until an update. Only save what you’re allowed to.")
        }
        .sheet(isPresented: $isLoggingIn) { InstagramLogin() }
        .sheet(item: $shared) { ShareSheet(urls: [model.url(of: $0)]) }
    }

    // MARK: - The link

    private var field: some View {
        HStack(spacing: 8) {
            TextField("Paste a link", text: $text)
                .foregroundStyle(Theme.text)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .focused($isTyping)
                .onSubmit(go)
            if text.isEmpty {
                PasteButton(payloadType: String.self) { texts in
                    Task { @MainActor in
                        text = texts.first ?? ""
                        go()
                    }
                }
                .labelStyle(.titleOnly)
                .buttonBorderShape(.capsule)
                .tint(Theme.fill)
            } else {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.secondary).frame(width: 32, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear the link")
                Button("Save", action: go).buttonStyle(PillButtonStyle()).disabled(model.isBusy)
            }
        }
        .padding(.leading, 20)
        .padding(.trailing, 8)
        .frame(minHeight: 58)
        .background(Theme.card, in: Capsule())
    }

    private func go() {
        isTyping = false
        guard !text.isEmpty else { return }
        quality = nil
        model.look(at: text)
    }

    @ViewBuilder
    private var status: some View {
        switch model.phase {
        case .idle: EmptyView()
        case .looking: waiting("Looking at the link…", part: nil)
        case .loading(let part, let text): waiting(text, part: part)
        case .asking(let found): question(found)
        case .done(let text): Label(text, systemImage: "checkmark.circle.fill").foregroundStyle(Theme.good).padding(.horizontal, 6)
        case .failed(let text, let needsLogin):
            VStack(alignment: .leading, spacing: 12) {
                Label(text, systemImage: "exclamationmark.circle.fill").foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true)
                if needsLogin { Button("Log in to Instagram") { isLoggingIn = true }.buttonStyle(MainButtonStyle()) }
            }
            .padding(.horizontal, 6)
        }
    }

    private func waiting(_ text: String, part: Double?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                if part == nil { ProgressView() }
                Text(text).foregroundStyle(Theme.text)
                Spacer(minLength: 0)
                Button("Cancel") { model.cancel() }.font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
            }
            if let part { ProgressBar(value: part) }
        }
        .padding(18)
        .card()
    }

    private func question(_ found: FoundMedia) -> some View {
        let choices = found.pieces[0], chosen = choices.first { $0.title == (quality ?? SaverModel.favorite) } ?? choices[0]
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(found.title).font(.body.weight(.semibold)).foregroundStyle(Theme.text).lineLimit(2)
                if let author = found.author { Text(author).font(.subheadline).foregroundStyle(Theme.secondary) }
            }
            .padding(.horizontal, 18)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) { ForEach(choices) { choice in ChoiceChip(title: choice.title, isOn: choice == chosen) { quality = choice.title } } }.padding(.horizontal, 18)
            }
            Button(chosen.size.map { "Save (\($0.formatted(.byteCount(style: .file))))" } ?? "Save") { model.save(found, as: chosen) }.buttonStyle(MainButtonStyle()).padding(.horizontal, 18)
        }
        .padding(.vertical, 18)
        .card()
    }

    private func row(_ media: SavedMedia) -> some View {
        HStack(spacing: 14) {
            SavedThumbnail(url: model.url(of: media), isSound: media.isSound)
            VStack(alignment: .leading, spacing: 2) {
                Text(media.title).font(.body.weight(.semibold)).foregroundStyle(Theme.text).lineLimit(1)
                Text("\(media.detail) · \(media.size.formatted(.byteCount(style: .file)))").font(.subheadline).foregroundStyle(Theme.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            Button("Share") { shared = media }.buttonStyle(PillButtonStyle(isProminent: false))
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .contextMenu { Button("Remove from this list", systemImage: "trash", role: .destructive) { withAnimation { model.delete(media) } } }
    }
}

private struct SavedThumbnail: View {
    let url: URL
    let isSound: Bool
    @State private var picture: UIImage?

    var body: some View {
        ZStack {
            Theme.chip
            if let picture { Image(uiImage: picture).resizable().scaledToFill() } else { Image(systemName: isSound ? "waveform" : "play.fill").foregroundStyle(Theme.accent) }
        }
        .frame(width: 54, height: 54)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityHidden(true)
        .task { if !isSound, picture == nil { picture = await Thumbnail.image(of: url, size: CGSize(width: 54, height: 54)) } }
    }
}
