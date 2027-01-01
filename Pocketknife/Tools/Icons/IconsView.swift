import SwiftUI

struct IconsView: View {
    @ObservedObject private var library = AppLibrary.shared
    @State private var search = ""
    @State private var chosen: Set<String> = []
    @State private var problem: Problem?
    @State private var attempt = 0
    @State private var saving = Saving.idle
    @Environment(\.dynamicTypeSize) private var textSize

    private enum Saving: Equatable { case idle, busy, done(Int), failed(String) }

    var body: some View {
        ToolPage(title: "Icon saver") {
            SearchField(prompt: "Search your apps", text: $search)
            if let problem {
                ProblemCard(problem: problem) { attempt += 1 }
            } else if library.apps.isEmpty {
                WaitingCard(text: "Looking at your apps…")
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: textSize.isAccessibilitySize ? 3 : 4), spacing: 18) {
                ForEach(shown) { app in
                    IconTile(app: app, isChosen: chosen.contains(app.id)) { chosen.formSymmetricDifference([app.id]) }
                }
            }
            .padding(.top, 4)
            if !library.apps.isEmpty && shown.isEmpty {
                Text("No app by that name").foregroundStyle(Theme.secondary).frame(maxWidth: .infinity, minHeight: 80)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if !chosen.isEmpty || saving != .idle { saveBar }
        }
        .animation(.snappy, value: chosen.isEmpty)
        .task(id: attempt) { await load() }
    }

    private var shown: [InstalledApp] {
        search.isEmpty ? library.apps : library.apps.filter { $0.name.localizedStandardContains(search) }
    }

    private func load() async {
        problem = nil
        do {
            await AppIcons.shared.load(try await library.load(fresh: attempt > 0))
        } catch {
            if !Task.isCancelled { problem = Problem(error) }
        }
    }

    private var saveBar: some View {
        VStack(spacing: 8) {
            if case .failed(let message) = saving {
                Text(message).font(.footnote).foregroundStyle(Theme.text).multilineTextAlignment(.center)
            }
            Button(action: save) {
                if saving == .busy { ProgressView().tint(.white) } else { Text(saveTitle) }
            }
            .buttonStyle(MainButtonStyle())
            .disabled(saving == .busy || chosen.isEmpty)
        }
        .padding(12)
        .glass(in: RoundedRectangle(cornerRadius: 36, style: .continuous))
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private var saveTitle: String {
        if case .done(let count) = saving, chosen.isEmpty { return count == 1 ? "Saved to Photos" : "Saved \(count) to Photos" }
        return chosen.count == 1 ? "Save 1 icon" : "Save \(chosen.count) icons"
    }

    private func save() {
        let ids = library.apps.map(\.id).filter(chosen.contains)
        saving = .busy
        Task {
            var pictures: [Data] = []
            for id in ids {
                if let picture = await AppStoreArtwork.picture(of: id) ?? AppIcons.shared.icons[id]?.pngData() { pictures.append(picture) }
            }
            do {
                guard !pictures.isEmpty else { throw CocoaError(.fileNoSuchFile) }
                try await PhotoSaver.save(pictures: pictures)
                chosen = []
                saving = .done(pictures.count)
                try? await Task.sleep(for: .seconds(4))
                if case .done = saving { saving = .idle }
            } catch {
                saving = .failed(error.localizedDescription)
            }
        }
    }
}

private struct IconTile: View {
    let app: InstalledApp
    let isChosen: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            VStack(spacing: 8) {
                AppIcon(app: app, size: 66)
                    .overlay(alignment: .topTrailing) {
                        if isChosen {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.title3)
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, Theme.fill)
                                .background(.white, in: Circle().inset(by: 3))
                                .offset(x: 8, y: -8)
                        }
                    }
                Text(app.name)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(app.name)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}
