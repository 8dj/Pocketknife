import PhotosUI
import QuickLook
import SwiftUI

struct VaultView: View {
    @StateObject private var model = VaultModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ToolPage(title: "Vault") {
            switch model.phase {
            case .new: NewVault(model: model)
            case .locked: LockedVault(model: model)
            case .open: OpenVault(model: model)
            }
        } buttons: {
            if model.phase == .open { GlassRoundButton(symbol: "lock", label: "Lock") { model.lock() } }
        }
        .onChange(of: scenePhase) {
            // Covered before iOS takes its picture for the app switcher.
            if model.phase == .open && scenePhase != .active { PrivacyCover.show() }
            if scenePhase == .background { model.lock() }
            if scenePhase == .active { PrivacyCover.hide() }
        }
        .onDisappear(perform: PrivacyCover.hide)
    }
}

// MARK: - Making one

private struct NewVault: View {
    @ObservedObject var model: VaultModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                ToolIcon(symbol: "lock.fill")
                VStack(alignment: .leading, spacing: 2) {
                    Text("A place only you can open").font(.title3.bold()).foregroundStyle(Theme.text)
                    Text("For photos, videos and files").font(.subheadline).foregroundStyle(Theme.secondary)
                }
            }
            NewPassword(button: "Create the vault", isBusy: model.work != nil) { password in Task { await model.create(password: password) } }
        }
        .padding(18)
        .card()
        VaultProblem(text: model.problem)
        FinePrint("\(Biometry.name) opens the vault. The password is for when it can’t, for example after you signed Pocketknife with another account. **Nobody can reset it**, so keep it somewhere safe.")
    }
}

/// Typed twice, because a typing mistake here would lock everything away.
private struct NewPassword: View {
    let button: String
    let isBusy: Bool
    let save: (String) -> Void
    @State private var first = ""
    @State private var second = ""

    var body: some View {
        VStack(spacing: 10) {
            PasswordField(title: "New password", text: $first, isNew: true)
            PasswordField(title: "The same one again", text: $second, isNew: true)
            if let hint { Text(hint).font(.footnote).foregroundStyle(Theme.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 18) }
            Button { save(first) } label: {
                if isBusy { ProgressView().tint(.white) } else { Text(button) }
            }
            .buttonStyle(MainButtonStyle())
            .disabled(isBusy || first.count < 8 || first != second)
        }
    }

    private var hint: String? {
        if first.count < 8 { return "At least 8 characters" }
        return second.isEmpty || first.hasPrefix(second) ? (first == second ? nil : "Type it once more") : "These two aren’t the same"
    }
}

private struct PasswordField: View {
    let title: String
    @Binding var text: String
    var isNew = false

    var body: some View {
        SecureField(title, text: $text)
            // iOS would put a password of its own into new ones, and then keep it in iCloud.
            .textContentType(isNew ? nil : .password)
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 18)
            .frame(minHeight: 48)
            .background(Theme.background, in: Capsule())
    }
}

private struct VaultProblem: View {
    let text: String?

    var body: some View {
        if let text {
            Label(text, systemImage: "exclamationmark.circle.fill")
                .foregroundStyle(Theme.warning)
                .padding(.horizontal, 6)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Getting in

private struct LockedVault: View {
    @ObservedObject var model: VaultModel
    @State private var password = ""
    @State private var isTyping = false

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "lock.fill").font(.system(size: 44, weight: .semibold)).foregroundStyle(Theme.accent).padding(.top, 12).accessibilityHidden(true)
            Text("Locked").font(.title3.bold()).foregroundStyle(Theme.text)
            if model.opensWithFace && !isTyping {
                Button { Task { await model.openWithFace() } } label: {
                    if model.work == nil { Label("Open with \(Biometry.name)", systemImage: Biometry.symbol) } else { ProgressView().tint(.white) }
                }
                .buttonStyle(MainButtonStyle())
                .disabled(model.work != nil)
                Button("Use the password") { isTyping = true }.foregroundStyle(Theme.accent).frame(minHeight: 44)
            } else {
                PasswordField(title: "Password", text: $password).onSubmit(open)
                Button(action: open) {
                    if model.work == nil { Text("Open") } else { ProgressView().tint(.white) }
                }
                .buttonStyle(MainButtonStyle())
                .disabled(password.isEmpty || model.work != nil)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .card()
        .task { await model.openWithFaceOnce() }
        VaultProblem(text: model.problem)
    }

    private func open() {
        guard !password.isEmpty else { return }
        Task { await model.open(password: password) }
    }
}

// MARK: - Inside

private struct OpenVault: View {
    @ObservedObject var model: VaultModel
    @State private var isChoosing = false
    @State private var isPickingPhotos = false
    @State private var isPickingFiles = false
    @State private var picked: [PhotosPickerItem] = []
    @State private var originals: Originals?
    @State private var isAskingAboutOriginals = false
    @State private var shown: URL?
    @State private var shared: SharedCopy?
    @State private var leaving: VaultItem?
    @State private var isAskingToDelete = false
    @State private var isChangingPassword = false

    private struct SharedCopy: Identifiable {
        let url: URL
        var id: URL { url }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(
                model.work ?? (model.items.isEmpty ? "Nothing in here yet" : model.items.count == 1 ? "1 item" : "\(model.items.count) items"),
                systemImage: model.work == nil ? "lock.open" : "hourglass"
            )
            .font(.subheadline)
            .foregroundStyle(Theme.secondary)
            .padding(.leading, 6)
            .accessibilityIdentifier("vault-status")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                ForEach(model.items) { item in
                    Button { Task { shown = await model.openCopy(of: item) } } label: { VaultTile(item: item) }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Share", systemImage: "square.and.arrow.up") {
                                Task { shared = await model.openCopy(of: item).map(SharedCopy.init) }
                            }
                            if item.isPicture || item.isMovie {
                                Button("Save to Photos", systemImage: "photo") { Task { await saveToPhotos(item) } }
                            }
                            Button("Delete", systemImage: "trash", role: .destructive) { leaving = item; isAskingToDelete = true }
                        }
                }
            }
            VaultProblem(text: model.problem)
            Button("Add photos or files") { isChoosing = true }
                .buttonStyle(MainButtonStyle())
                .disabled(model.work != nil)
                .confirmationDialog("Add to the vault", isPresented: $isChoosing) {
                    Button("Photos and videos") { isPickingPhotos = true }
                    Button("Files") { isPickingFiles = true }
                }
            FinePrint("Hold one to share, save or delete it. Everything is kept only on this iPhone, so **deleting Pocketknife deletes the vault too**.")
            Button("Change the password") { isChangingPassword = true }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.accent)
                .padding(.horizontal, 20)
                .frame(minHeight: 32)
        }
        .photosPicker(
            isPresented: $isPickingPhotos, selection: $picked, maxSelectionCount: 100, matching: .any(of: [.images, .videos]),
            preferredItemEncoding: .current, photoLibrary: .shared()
        )
        .onChange(of: picked) {
            guard !picked.isEmpty else { return }
            let items = picked
            picked = []
            Task { await add(items) }
        }
        .fileImporter(isPresented: $isPickingFiles, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { Task { await add(urls) } }
        }
        // An alert, because nobody tapped anything to get this question. It has to say both answers.
        .alert(originals?.question ?? "", isPresented: $isAskingAboutOriginals) {
            Button("Delete the originals", role: .destructive) { Task { await deleteOriginals() } }
            Button("Keep them", role: .cancel) {}
        } message: {
            Text("A locked copy is in the vault now.")
        }
        .confirmationDialog("Delete “\(leaving?.name ?? "")”?", isPresented: $isAskingToDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { if let leaving { withAnimation { model.delete(leaving) } } }
        } message: {
            Text("It can’t be brought back.")
        }
        .quickLookPreview($shown)
        .onChange(of: shown) { if shown == nil { VaultStore.removeOpenCopies() } }
        .sheet(item: $shared, onDismiss: VaultStore.removeOpenCopies) { ShareSheet(urls: [$0.url]) }
        .sheet(isPresented: $isChangingPassword) { ChangePassword(model: model) }
    }

    private func add(_ items: [PhotosPickerItem]) async {
        var files: [URL] = [], owners: [URL: String] = [:], incomplete = false
        for item in items {
            guard let found = await PhotoOriginal.files(of: item) else {
                model.problem = "iOS didn’t hand over every photo. Photos that are only in iCloud need an internet connection."
                continue
            }
            files += found.urls
            incomplete = incomplete || !found.isComplete
            // Without everything that belongs to a photo, its original isn't offered for deletion.
            if found.isComplete, let id = item.itemIdentifier { for url in found.urls { owners[url] = id } }
        }
        let added = Set(await model.add(files))
        for file in files { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let whole = Set(owners.values).filter { id in owners.allSatisfy { $0.value != id || added.contains($0.key) } }
        await offer(whole.isEmpty ? nil : .photos(Array(whole)))
    }

    private func add(_ urls: [URL]) async {
        var copies: [URL: URL] = [:]
        for url in urls {
            let isScoped = url.startAccessingSecurityScopedResource()
            if let copy = try? PickedFile(borrowed: url).url { copies[copy] = url }
            if isScoped { url.stopAccessingSecurityScopedResource() }
        }
        if copies.count < urls.count { model.problem = "iOS didn’t hand over every file." }
        let added = await model.add(Array(copies.keys))
        for copy in copies.keys { try? FileManager.default.removeItem(at: copy.deletingLastPathComponent()) }
        await offer(added.isEmpty ? nil : .files(added.compactMap { copies[$0] }))
    }

    private func offer(_ found: Originals?) async {
        // A question can't come up while the picker is still sliding away.
        try? await Task.sleep(for: .milliseconds(700))
        guard let found, model.phase == .open else { return }
        originals = found
        isAskingAboutOriginals = true
    }

    private func deleteOriginals() async {
        do { try await originals?.delete() } catch { model.problem = error.localizedDescription }
    }

    private func saveToPhotos(_ item: VaultItem) async {
        guard let copy = await model.openCopy(of: item) else { return }
        defer { VaultStore.removeOpenCopies() }
        do {
            if item.isMovie { try await PhotoSaver.save(video: copy) } else { try await PhotoSaver.save(pictures: [Data(contentsOf: copy)]) }
        } catch { model.problem = error.localizedDescription }
    }
}

private struct VaultTile: View {
    let item: VaultItem

    var body: some View {
        Theme.card
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let thumbnail = item.thumbnail.flatMap(UIImage.init) {
                    Image(uiImage: thumbnail).resizable().scaledToFill()
                } else {
                    VStack(spacing: 6) {
                        Image(systemName: item.isMovie ? "film" : "doc").font(.title2).foregroundStyle(Theme.accent)
                        Text(item.name).font(.caption2).foregroundStyle(Theme.secondary).lineLimit(2).multilineTextAlignment(.center)
                    }
                    .padding(8)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if item.isMovie { Image(systemName: "play.fill").font(.caption).foregroundStyle(.white).shadow(radius: 3).padding(10) }
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(item.name)
            .accessibilityAddTraits(.isButton)
    }
}

private struct ChangePassword: View {
    @ObservedObject var model: VaultModel
    @Environment(\.dismiss) private var dismiss
    @State private var isBusy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Change the password").font(.title2.bold()).foregroundStyle(Theme.text)
            NewPassword(button: "Change it", isBusy: isBusy) { password in
                isBusy = true
                Task { await model.change(password: password); dismiss() }
            }
            .padding(18)
            .card()
            Text("The old one stops working right away.").font(.footnote).foregroundStyle(Theme.secondary)
            Spacer(minLength: 0)
        }
        .padding(22)
        .background(Theme.background.ignoresSafeArea())
        .presentationDetents([.medium, .large])
    }
}

/// Hides the vault in the app switcher, above sheets and previews too.
@MainActor
enum PrivacyCover {
    private static var covers: [UIView] = []

    static func show() {
        guard covers.isEmpty else { return }
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        covers = windows.map { window in
            let cover = UIView(frame: window.bounds)
            cover.backgroundColor = UIColor(Theme.background)
            cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            window.addSubview(cover)
            return cover
        }
    }

    static func hide() {
        covers.forEach { $0.removeFromSuperview() }
        covers = []
    }
}
