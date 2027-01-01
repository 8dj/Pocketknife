import PhotosUI
import QuickLookThumbnailing
import SwiftUI

/// Photos and videos from the library, without what the camera wrote into them.
struct PhotoCleanerView: View {
    @StateObject private var model = CleaningModel()
    @State private var picked: [PhotosPickerItem] = []
    @State private var isPicking = false
    @State private var preview: UIImage?

    var body: some View {
        ToolPage(title: "Photo cleaner") {
            Button { isPicking = true } label: { picture }
                .buttonStyle(.plain)
                .accessibilityLabel(model.files.isEmpty ? "Choose photos" : "Choose other photos")
            CleaningResult(model: model, noun: "photo", save: save)
        } buttons: {
            if !model.files.isEmpty {
                GlassRoundButton(symbol: "photo.on.rectangle", label: "Choose others") { isPicking = true }
            }
        }
        .photosPicker(isPresented: $isPicking, selection: $picked, maxSelectionCount: 50, matching: .any(of: [.images, .videos]), preferredItemEncoding: .current)
        .onChange(of: picked) {
            guard !picked.isEmpty else { return }
            let items = picked
            picked = []
            Task { await open(items) }
        }
    }

    private var picture: some View {
        ZStack {
            Theme.chip
            if let preview {
                Image(uiImage: preview).resizable().scaledToFill()
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "photo.badge.plus").font(.system(size: 34))
                    Text(model.files.isEmpty ? "Choose photos or videos" : "No preview")
                        .fontWeight(.semibold)
                }
                .foregroundStyle(Theme.accent)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 206)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(alignment: .bottomTrailing) {
            if model.files.count > 1 {
                Text("\(model.files.count) chosen")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 36)
                    .glass(in: Capsule())
                    .padding(12)
            }
        }
        .contentShape(Rectangle())
    }

    private func open(_ items: [PhotosPickerItem]) async {
        preview = nil
        var urls: [URL] = []
        for item in items {
            if let file = try? await item.loadTransferable(type: PickedFile.self) { urls.append(file.url) }
        }
        guard !urls.isEmpty else {
            model.problem = "iOS didn’t hand over the photos. Photos that are only in iCloud need an internet connection."
            return
        }
        preview = await Self.thumbnail(of: urls[0])
        await model.open(urls)
    }

    private func save(_ copies: [URL]) async throws {
        for copy in copies {
            if FileCleaner(url: copy)?.kind == .media {
                try await PhotoSaver.save(video: copy)
            } else {
                try await PhotoSaver.save(pictures: [Data(contentsOf: copy)])
            }
        }
    }

    private static func thumbnail(of url: URL) async -> UIImage? {
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 640, height: 420), scale: 2, representationTypes: .thumbnail)
        return try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).uiImage
    }
}

/// The library only lends a file for a moment, so this keeps a copy.
struct PickedFile: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { try PickedFile(borrowed: $0.file) }
        FileRepresentation(importedContentType: .movie) { try PickedFile(borrowed: $0.file) }
    }

    init(borrowed: URL) throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        url = folder.appending(path: borrowed.lastPathComponent)
        try FileManager.default.copyItem(at: borrowed, to: url)
    }
}

/// Any other file.
struct MetadataView: View {
    @StateObject private var model = CleaningModel()
    @State private var isPicking = false

    var body: some View {
        ToolPage(title: "Metadata") {
            Button { isPicking = true } label: { file }
                .buttonStyle(.plain)
                .accessibilityHint("Chooses a file")
            CleaningResult(model: model, noun: "file", save: nil)
            if model.phase == .empty {
                FinePrint("Works with pictures, PDFs, videos, recordings, music, and Word, Excel and PowerPoint files.")
            }
        } buttons: {
            if !model.files.isEmpty { GlassRoundButton(symbol: "doc.badge.plus", label: "Choose another file") { isPicking = true } }
        }
        .fileImporter(isPresented: $isPicking, allowedContentTypes: FileCleaner.types) { result in
            guard case .success(let url) = result else { return }
            let isScoped = url.startAccessingSecurityScopedResource()
            let copy = try? PickedFile(borrowed: url)
            if isScoped { url.stopAccessingSecurityScopedResource() }
            guard let copy else {
                model.problem = CleaningError.unreadable.localizedDescription
                return
            }
            Task { await model.open([copy.url]) }
        }
    }

    private var file: some View {
        HStack(spacing: 14) {
            ToolIcon(symbol: model.files.isEmpty ? "doc.badge.plus" : "doc.text")
            VStack(alignment: .leading, spacing: 2) {
                Text(model.files.first?.lastPathComponent ?? "Choose a file")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(model.files.first.map(Self.summary) ?? "See what it says about you")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .card()
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private static func summary(of url: URL) -> String {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return "\(url.pathExtension.uppercased()) · \(Int64(size).formatted(.byteCount(style: .file)))"
    }
}
