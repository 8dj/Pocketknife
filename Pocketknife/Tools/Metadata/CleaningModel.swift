import CoreLocation
import SwiftUI

/// The files that are being cleaned, for both the Photo cleaner and Metadata.
@MainActor
final class CleaningModel: ObservableObject {
    enum Phase: Equatable { case empty, reading, ready, cleaning, done }

    @Published private(set) var phase = Phase.empty
    @Published private(set) var files: [URL] = []
    @Published private(set) var rows: [Row] = []
    @Published private(set) var copies: [URL] = []
    @Published var problem: String?

    /// One kind of detail. With several files it says in how many it is.
    struct Row: Identifiable, Equatable {
        let kind: HiddenDetail.Kind
        let title: String
        var value: String
        var id: String { title }
    }

    func open(_ urls: [URL]) async {
        problem = nil
        copies = []
        rows = []
        let cleaners = urls.compactMap(FileCleaner.init)
        guard !cleaners.isEmpty else {
            phase = .empty
            problem = CleaningError.unsupported.localizedDescription
            return
        }
        files = cleaners.map(\.url)
        phase = .reading
        do {
            var found: [[HiddenDetail]] = []
            for cleaner in cleaners { found.append(try await Self.details(of: cleaner)) }
            rows = Self.rows(for: found)
            phase = .ready
            if found.count == 1, let place = found[0].first(where: { $0.latitude != nil }) { await nameThePlace(place) }
        } catch {
            phase = .empty
            files = []
            problem = error.localizedDescription
        }
    }

    func clean() async {
        phase = .cleaning
        problem = nil
        do {
            var copies: [URL] = []
            for file in files { copies.append(try await Self.cleanCopy(of: file)) }
            self.copies = copies
            phase = .done
        } catch {
            phase = .ready
            problem = error.localizedDescription
        }
    }

    static func rows(for files: [[HiddenDetail]]) -> [Row] {
        if files.count == 1 {
            var rows: [Row] = []
            for detail in files[0] where !rows.contains(where: { $0.title == detail.title }) {
                rows.append(Row(kind: detail.kind, title: detail.title, value: detail.value))
            }
            return rows
        }
        let titles = Dictionary(grouping: files.flatMap { Set($0.map(\.title)) }, by: { $0 }).mapValues(\.count)
        let kinds = Dictionary(files.flatMap { $0 }.map { ($0.title, $0.kind) }, uniquingKeysWith: { first, _ in first })
        return titles.map { title, count in
            Row(kind: kinds[title] ?? .identifier, title: title, value: count == files.count ? "in all \(count)" : "in \(count) of \(files.count)")
        }
        .sorted { ($0.kind, $0.title) < ($1.kind, $1.title) }
    }

    private func nameThePlace(_ place: HiddenDetail) async {
        guard let latitude = place.latitude, let longitude = place.longitude,
              let found = try? await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: latitude, longitude: longitude)).first,
              let index = rows.firstIndex(where: { $0.kind == .place }) else { return }
        let name = [found.locality ?? found.name, found.country].compactMap { $0 }.joined(separator: ", ")
        if !name.isEmpty { rows[index].value = name }
    }

    nonisolated private static func details(of cleaner: FileCleaner) async throws -> [HiddenDetail] { try await cleaner.details() }

    nonisolated private static func cleanCopy(of file: URL) async throws -> URL {
        guard let cleaner = FileCleaner(url: file) else { throw CleaningError.unsupported }
        return try await cleaner.cleanCopy()
    }
}

/// What is hidden, and then the button that leaves it behind.
struct CleaningResult: View {
    @ObservedObject var model: CleaningModel
    let noun: String
    let save: (([URL]) async throws -> Void)?
    @State private var isSharing = false
    @State private var didSave = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let problem = model.problem {
                Label(problem, systemImage: "exclamationmark.circle.fill")
                    .foregroundStyle(Theme.warning)
                    .padding(.horizontal, 6)
            }
            switch model.phase {
            case .empty: EmptyView()
            case .reading: WaitingCard(text: "Looking for hidden details…")
            case .ready, .cleaning: found
            case .done: finished
            }
        }
        .sheet(isPresented: $isSharing) { ShareSheet(urls: model.copies) }
        .onChange(of: model.phase) { didSave = false }
    }

    @ViewBuilder
    private var found: some View {
        if model.rows.isEmpty {
            outcome(title: "Nothing is hidden", text: "There is nothing to clean in \(model.files.count == 1 ? "this \(noun)" : "these \(noun)s").")
        } else {
            SectionLabel("Hidden in \(model.files.count == 1 ? "this \(noun)" : "these \(model.files.count) \(noun)s")")
            VStack(spacing: 0) {
                ForEach(model.rows) { row in
                    SettingsRow(isLast: row.id == model.rows.last?.id) {
                        HStack(spacing: 14) {
                            Image(systemName: symbol(for: row.kind))
                                .foregroundStyle(row.kind == .place || row.kind == .person ? Theme.warning : Theme.accent)
                                .frame(width: 24)
                                .accessibilityHidden(true)
                            Text(row.title).foregroundStyle(Theme.text)
                            Spacer(minLength: 8)
                            Text(row.value).foregroundStyle(Theme.secondary).lineLimit(2).multilineTextAlignment(.trailing)
                        }
                        .padding(.vertical, 8)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .card()
            Button { Task { await model.clean() } } label: {
                if model.phase == .cleaning { ProgressView().tint(.white) } else {
                    Text(model.files.count == 1 ? "Make a clean copy" : "Make \(model.files.count) clean copies")
                }
            }
            .buttonStyle(MainButtonStyle())
            .disabled(model.phase == .cleaning)
            Text("Your original stays as it is.")
                .font(.footnote)
                .foregroundStyle(Theme.secondary)
                .frame(maxWidth: .infinity)
        }
    }

    private var finished: some View {
        VStack(spacing: 14) {
            outcome(title: "Nothing hidden left", text: "The clean \(model.copies.count == 1 ? "copy is" : "copies are") ready.")
            if let save {
                Button(didSave ? "Saved to Photos" : "Save to Photos") {
                    Task {
                        do { try await save(model.copies); didSave = true } catch { model.problem = error.localizedDescription }
                    }
                }
                .buttonStyle(MainButtonStyle())
                .disabled(didSave)
                Button("Share") { isSharing = true }.buttonStyle(MainButtonStyle(tint: Theme.chip, label: Theme.text))
            } else {
                Button("Save or share") { isSharing = true }.buttonStyle(MainButtonStyle())
            }
        }
    }

    private func outcome(title: String, text: String) -> some View {
        VStack(spacing: 10) {
            CheckBadge(size: 52)
            Text(title).font(.title3.bold()).foregroundStyle(Theme.text)
            Text(text).font(.subheadline).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity, minHeight: 190)
        .card()
        .accessibilityElement(children: .combine)
    }

    private func symbol(for kind: HiddenDetail.Kind) -> String {
        switch kind {
        case .place: return "mappin.and.ellipse"
        case .person: return "person"
        case .date: return "calendar"
        case .device: return "camera"
        case .software: return "wand.and.stars"
        case .text: return "text.alignleft"
        case .identifier: return "tag"
        }
    }
}
