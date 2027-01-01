import SwiftUI

@MainActor
final class HomeScreenModel: ObservableObject {
    @Published private(set) var current: HomeLayout?
    @Published private(set) var saved: [SavedLayout] = []
    @Published private(set) var problem: Problem?
    /// The one that is being put back.
    @Published private(set) var busy: UUID?
    @Published private(set) var message: String?
    private let store = SavedLayouts()

    func load() async {
        problem = nil
        saved = store.all()
        do {
            try await Connection.shared.requireReady()
            current = try await Self.read()
            // Only for the pictures and for knowing what is still installed.
            _ = try? await AppLibrary.shared.load()
            await AppIcons.shared.load(AppLibrary.shared.apps)
        } catch { if !Task.isCancelled { problem = Problem(error) } }
    }

    func save(as name: String) async {
        message = nil
        do {
            let layout = try await Self.read()
            try store.save(layout, name: name.isEmpty ? Self.standardName : name)
            (current, saved) = (layout, store.all())
        } catch { problem = Problem(error) }
    }

    func restore(_ wanted: SavedLayout) async {
        guard busy == nil else { return }
        (busy, message, problem) = (wanted.id, nil, nil)
        defer { busy = nil }
        do {
            // A way back, in case this turns out to be worse.
            try store.save(try await Self.read(), name: "Before “\(wanted.name)”")
            let installed = Set(try await AppLibrary.shared.load(fresh: true).map(\.id))
            let moved = try await Self.restore(wanted.layout, installed: installed)
            message = moved == 0 ? "Everything is back like “\(wanted.name)”." : "Done, but iOS put \(moved == 1 ? "1 app" : "\(moved) apps") somewhere else."
            (current, saved) = (try await Self.read(), store.all())
        } catch {
            saved = store.all()
            problem = Problem(error)
        }
    }

    func rename(_ layout: SavedLayout, to name: String) {
        guard !name.isEmpty else { return }
        try? store.rename(layout, to: name)
        saved = store.all()
    }

    func delete(_ layout: SavedLayout) {
        store.delete(layout)
        saved = store.all()
    }

    static var standardName: String { "Layout of \(Date.now.formatted(.dateTime.day().month()))" }

    private static func read() async throws -> HomeLayout {
        #if targetEnvironment(simulator)
        return SimulatedPhone.layout
        #else
        return try await Tunnel.run(HomeLayout.read)
        #endif
    }

    private static func restore(_ layout: HomeLayout, installed: Set<String>) async throws -> Int {
        #if targetEnvironment(simulator)
        try await Task.sleep(for: .seconds(1))
        return 0
        #else
        return try await Tunnel.run { try layout.restore(installed: installed, over: $0) }
        #endif
    }
}

struct HomeScreenView: View {
    @StateObject private var model = HomeScreenModel()
    @State private var attempt = 0
    @State private var name = ""
    @State private var isNaming = false
    @State private var chosen: SavedLayout?
    @State private var isAskingToRestore = false
    @State private var isRenaming = false
    @State private var isAskingToDelete = false

    var body: some View {
        ToolPage(title: "Home Screen backup") {
            if let problem = model.problem { ProblemCard(problem: problem) { attempt += 1 } }
            if let current = model.current { now(current) } else if model.problem == nil { WaitingCard(text: "Looking at your Home Screen…") }
            if let message = model.message {
                Label(message, systemImage: "checkmark.circle.fill").foregroundStyle(Theme.good).padding(.horizontal, 6)
            }
            if !model.saved.isEmpty {
                SectionLabel("Saved layouts")
                VStack(spacing: 0) {
                    ForEach(model.saved) { layout in SettingsRow(isLast: layout.id == model.saved.last?.id) { row(layout) } }
                }
                .card()
            }
            FinePrint("Restoring puts every app back where it was. Your layout right now is saved first, and newer apps go on a page at the end. Hold a layout to rename or delete it.")
        }
        .task(id: attempt) { await model.load() }
        .alert("Name this layout", isPresented: $isNaming) {
            TextField("Name", text: $name)
            Button("Save") { Task { await model.save(as: name) } }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Rename", isPresented: $isRenaming) {
            TextField("Name", text: $name)
            Button("Save") { if let chosen { model.rename(chosen, to: name) } }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Put everything back like “\(chosen?.name ?? "")”?", isPresented: $isAskingToRestore, titleVisibility: .visible) {
            Button("Restore") { if let chosen { Task { await model.restore(chosen) } } }
        }
        .confirmationDialog("Delete “\(chosen?.name ?? "")”?", isPresented: $isAskingToDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { if let chosen { withAnimation { model.delete(chosen) } } }
        }
    }

    private func now(_ layout: HomeLayout) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("This layout").font(.title3.bold()).foregroundStyle(Theme.text)
                Spacer()
                Text(layout.pages == 1 ? "1 page" : "\(layout.pages) pages").foregroundStyle(Theme.secondary)
            }
            .padding(.horizontal, 18)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(Array(layout.lists.dropFirst().enumerated()), id: \.offset) { MiniPage(entries: $1) }
                }
                .padding(.horizontal, 18)
            }
            .accessibilityHidden(true)
            Button("Back it up") {
                name = HomeScreenModel.standardName
                isNaming = true
            }
            .buttonStyle(MainButtonStyle())
            .padding(.horizontal, 18)
        }
        .padding(.vertical, 18)
        .card()
    }

    private func row(_ layout: SavedLayout) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(layout.name).font(.body.weight(.semibold)).foregroundStyle(Theme.text).lineLimit(1)
                Text(layout.date.formatted(date: .abbreviated, time: .shortened)).font(.subheadline).foregroundStyle(Theme.secondary)
            }
            Spacer(minLength: 0)
            if model.busy == layout.id {
                ProgressView().padding(.trailing, 20)
            } else {
                Button("Restore") { chosen = layout; isAskingToRestore = true }.buttonStyle(PillButtonStyle(isProminent: false)).disabled(model.busy != nil || model.current == nil)
            }
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .contextMenu {
            Button("Rename", systemImage: "pencil") { chosen = layout; name = layout.name; isRenaming = true }
            Button("Delete", systemImage: "trash", role: .destructive) { chosen = layout; isAskingToDelete = true }
        }
    }
}

/// One page of the Home Screen, as small as a stamp.
private struct MiniPage: View {
    let entries: [Any]
    @ObservedObject private var icons = AppIcons.shared
    private let side: CGFloat = 20

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 6) { ForEach(Array(row.enumerated()), id: \.offset) { cell($1) } }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(width: side * 4 + 38, height: 188, alignment: .topLeading)
        .background(Theme.chip, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    /// Four next to each other. Widgets get a line of their own.
    private var rows: [[HomeLayout.Item]] {
        var rows: [[HomeLayout.Item]] = []
        for item in entries.map(HomeLayout.item) {
            if case .widget = item { rows.append([item]); continue }
            if let last = rows.last, last.count < 4, !last.contains(where: { if case .widget = $0 { return true } else { return false } }) {
                rows[rows.count - 1].append(item)
            } else { rows.append([item]) }
        }
        return rows
    }

    @ViewBuilder
    private func cell(_ item: HomeLayout.Item) -> some View {
        let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
        switch item {
        case .app(let id):
            if let icon = icons.icons[id] { Image(uiImage: icon).resizable().frame(width: side, height: side).clipShape(shape) } else { shape.fill(Theme.fill.opacity(0.5)).frame(width: side, height: side) }
        case .folder(_, let apps):
            shape.fill(Theme.card).frame(width: side, height: side).overlay {
                Text("\(apps.count)").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.secondary)
            }
        case .widget(let size):
            RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.fill.opacity(0.25))
                .frame(width: size == "small" ? side * 2 + 6 : nil, height: size == "large" ? side * 4 + 18 : side * 2 + 6)
        case .other: shape.fill(Theme.card).frame(width: side, height: side)
        }
    }
}
