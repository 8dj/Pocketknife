import SwiftUI

/// The rounded search box on top of a list.
struct SearchField: View {
    let prompt: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass")
                .fontWeight(.semibold)
                .foregroundStyle(Theme.text)
                .accessibilityHidden(true)
            TextField(prompt, text: $text)
                .foregroundStyle(Theme.text)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.secondary).frame(width: 32, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.leading, 18)
        .padding(.trailing, 10)
        .frame(minHeight: 48)
        .background(Theme.card, in: Capsule())
    }
}

/// One of a few choices next to each other.
struct ChoiceChip: View {
    let title: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) { ChipLabel(title: title, isOn: isOn) }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

struct ChipLabel: View {
    let title: String
    let isOn: Bool
    var showsArrow = false

    var body: some View {
        HStack(spacing: 6) {
            Text(title).lineLimit(1)
            if showsArrow { Image(systemName: "chevron.down").font(.caption.weight(.bold)).accessibilityHidden(true) }
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(isOn ? .white : Theme.text)
        .padding(.horizontal, 18)
        .frame(minHeight: 44)
        .background(isOn ? Theme.fill : Theme.chip, in: Capsule())
        .contentShape(Capsule())
    }
}

/// A file on its way out of the app.
struct SharedFile: Identifiable {
    let id = UUID()
    let name: String
    let data: Data
}

/// iOS's own sheet for sending and saving files.
struct ShareSheet: UIViewControllerRepresentable {
    let urls: [URL]

    init(urls: [URL]) { self.urls = urls }

    /// The file only exists for the sheet, in a folder iOS empties by itself.
    init(file: SharedFile) {
        let folder = URL.temporaryDirectory.appending(path: file.id.uuidString, directoryHint: .isDirectory)
        let url = folder.appending(path: file.name)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? file.data.write(to: url)
        urls = [url]
    }

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: urls, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
