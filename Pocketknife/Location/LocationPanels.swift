import SwiftUI
import UniformTypeIdentifiers

/// The glass sheet every panel sits on.
private struct Panel<Content: View>: View {
    var spacing: CGFloat = 16
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) { content }
            .padding(18)
            .frame(maxWidth: 520)
            .glass(in: RoundedRectangle(cornerRadius: 32, style: .continuous))
    }
}

private struct PanelTitle: View {
    let title: String
    let detail: String
    var isActive = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.title3.bold())
                .foregroundStyle(Theme.text)
                .lineLimit(2)
            Text(detail)
                .font(.subheadline.weight(isActive ? .semibold : .regular))
                .foregroundStyle(isActive ? Theme.accent : Theme.glassSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Text that turns into a spinner while something is happening.
private struct WorkingLabel: View {
    let title: String
    let isWorking: Bool

    var body: some View {
        if isWorking {
            ProgressView().tint(.white)
        } else {
            Text(title)
        }
    }
}

private struct RealLocationButton: View {
    @ObservedObject var model: LocationModel

    var body: some View {
        Button { model.useRealLocation() } label: {
            if model.isWorking {
                ProgressView().tint(Theme.background)
            } else {
                Text("Go back to real location")
            }
        }
        .buttonStyle(MainButtonStyle(tint: Theme.text, label: Theme.background))
        .disabled(model.isWorking)
    }
}

// MARK: - Spot

struct SpotPanel: View {
    @ObservedObject var model: LocationModel
    @ObservedObject private var saved = SavedItems.shared

    var body: some View {
        Panel {
            if let place = model.selection ?? model.fakePlace {
                HStack(spacing: 12) {
                    PanelTitle(
                        title: place.name,
                        detail: model.isSelectionActive || model.selection == nil ? "Your iPhone is here now" : place.coordinateText,
                        isActive: model.isSelectionActive || model.selection == nil
                    )
                    Button { saved.toggle(place) } label: {
                        Image(systemName: saved.contains(place) ? "bookmark.fill" : "bookmark")
                    }
                    .buttonStyle(RoundButtonStyle())
                    .accessibilityLabel(saved.contains(place) ? "Remove from saved" : "Save this place")
                }
            } else if !model.isOnRoute {
                PanelTitle(title: "Where to?", detail: "Tap the map or search a place.")
            }

            if model.isOnRoute, model.selection == nil {
                PanelTitle(title: "You’re on a route", detail: "Tap the map to go somewhere else.")
            }

            if model.selection != nil, !model.isSelectionActive {
                Button { model.setLocation() } label: {
                    WorkingLabel(title: "Set location", isWorking: model.isWorking)
                }
                .buttonStyle(MainButtonStyle())
                .disabled(model.isWorking)
            }
            if model.isFaking {
                if model.isSelectionActive || model.selection == nil {
                    RealLocationButton(model: model)
                } else {
                    Button("Go back to real location") { model.useRealLocation() }
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .disabled(model.isWorking)
                }
            }
        }
    }
}

// MARK: - Route

struct RoutePanel: View {
    @ObservedObject var model: LocationModel
    @State private var didSave = false

    var body: some View {
        Panel(spacing: 14) {
            if model.isPickingStart {
                HStack(spacing: 12) {
                    PanelTitle(title: "Start where?", detail: "Tap the map or search a place.")
                    Button("Cancel") { model.cancelPickingStart() }
                        .font(.body.weight(.semibold))
                        .frame(minHeight: 44)
                }
            } else if model.isRouting {
                HStack(spacing: 12) {
                    PanelTitle(title: title, detail: "Finding the way…")
                    ProgressView()
                }
                modes
            } else if model.path.isEmpty {
                PanelTitle(title: "Where are you going?", detail: "Tap the map or search a place. You’ll start from where you are now.")
                modes
            } else {
                header
                modes
                Slider(value: Binding(get: { model.player.progress }, set: { model.seek(to: $0) }))
                    .tint(Theme.fill)
                    .accessibilityLabel("Position on the route")
                controls
            }
        }
        .onChange(of: model.path.count) { didSave = false }
    }

    private var title: String {
        model.routeName ?? model.end.map { "To \($0.name)" } ?? "Route"
    }

    private var detail: String {
        if model.player.isFinished, model.isOnRoute { return "You’ve arrived" }
        let total = Self.distance(model.player.length)
        if model.isOnRoute {
            return "\(Self.distance(model.player.length - model.player.travelled)) left of \(total)"
        }
        return model.isStraightLine ? "\(total), straight line. No roads found." : "\(total) from \(startName)"
    }

    private var startName: String {
        guard let start = model.start else { return "its start" }
        return start.name == "Where you are" ? "where you are" : start.name
    }

    private static func distance(_ meters: Double) -> String {
        Measurement(value: max(meters, 0), unit: UnitLength.meters)
            .formatted(.measurement(width: .abbreviated, usage: .road))
    }

    private var header: some View {
        HStack(spacing: 8) {
            PanelTitle(title: title, detail: detail, isActive: model.isPlaying)
            if !model.isOnRoute {
                Menu {
                    Button("Change start", systemImage: "flag") { model.pickStart() }
                    Button("Clear route", systemImage: "trash", role: .destructive) { model.clearRoute() }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .menuStyle(.button)
                .buttonStyle(RoundButtonStyle())
                .accessibilityLabel("Route options")
            }
            Button {
                model.saveRoute()
                didSave = true
            } label: {
                Image(systemName: didSave ? "bookmark.fill" : "bookmark")
            }
            .buttonStyle(RoundButtonStyle())
            .disabled(didSave)
            .accessibilityLabel(didSave ? "Route saved" : "Save this route")
        }
    }

    private var modes: some View {
        HStack(spacing: 6) {
            ForEach(MovementMode.allCases) { mode in
                let isSelected = model.mode == mode
                Button { model.setMode(mode) } label: {
                    VStack(spacing: 3) {
                        Image(systemName: mode.symbol).font(.title3)
                        Text(mode.name).font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(isSelected ? Theme.accent : Theme.text)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(isSelected ? Theme.glassButton : .clear, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }

    private var controls: some View {
        HStack(spacing: 10) {
            if model.isFaking {
                Button { model.useRealLocation() } label: {
                    Image(systemName: "stop.fill")
                }
                .buttonStyle(RoundButtonStyle(size: 50))
                .disabled(model.isWorking)
                .accessibilityLabel("Stop and go back to real location")
            }
            Button { model.playOrPause() } label: {
                WorkingLabel(title: playTitle, isWorking: model.isWorking)
            }
            .buttonStyle(MainButtonStyle())
            .disabled(model.isWorking)
            Button { model.nextSpeed() } label: {
                Text("\(Int(model.multiplier))×").font(.body.bold())
            }
            .buttonStyle(RoundButtonStyle(size: 50))
            .accessibilityLabel("Playback speed")
            .accessibilityValue("\(Int(model.multiplier)) times")
        }
    }

    private var playTitle: String {
        if model.isPlaying { return "Pause" }
        if model.isOnRoute { return model.player.isFinished ? "Go again" : "Keep going" }
        return "Start moving"
    }
}

// MARK: - Saved

struct SavedPanel: View {
    @ObservedObject var model: LocationModel
    @ObservedObject private var saved = SavedItems.shared
    @State private var isImporting = false
    @State private var listHeight: CGFloat = 58

    var body: some View {
        Panel(spacing: 6) {
            HStack {
                heading(saved.places.isEmpty && !saved.routes.isEmpty ? "Routes" : "Places")
                Spacer()
                Button { isImporting = true } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(RoundButtonStyle())
                .accessibilityLabel("Import a route file")
            }

            if saved.places.isEmpty, saved.routes.isEmpty {
                Text("Nothing saved yet. Tap the bookmark on a place or route to keep it here, or tap + to import a GPX, KML or GeoJSON route.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.glassSecondary)
                    .padding(.bottom, 4)
            } else {
                ScrollView {
                    list.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { listHeight = $0 }
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: min(listHeight, 340))
            }
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: RouteImporter.supportedTypes) { result in
            switch result {
            case .success(let url): model.importRoute(from: url)
            case .failure(let error): model.problem = error.localizedDescription
            }
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(saved.places) { place in
                row(place.name, detail: place.area.isEmpty ? place.coordinateText : place.area, symbol: "mappin") {
                    model.tab = .spot
                    model.choose(place, movingCamera: true)
                } delete: {
                    saved.remove(place)
                }
                if place.id != saved.places.last?.id { divider }
            }
            if !saved.places.isEmpty, !saved.routes.isEmpty {
                heading("Routes").padding(.top, 14).padding(.bottom, 4)
            }
            ForEach(saved.routes) { route in
                row(route.name, detail: "\(route.mode.name), \(distance(route.distance))", symbol: route.mode.symbol) {
                    model.open(route)
                } delete: {
                    saved.remove(routeWithID: route.id)
                }
                if route.id != saved.routes.last?.id { divider }
            }
        }
    }

    private func distance(_ meters: Double) -> String {
        Measurement(value: meters, unit: UnitLength.meters).formatted(.measurement(width: .abbreviated, usage: .road))
    }

    private var divider: some View { Divider().padding(.leading, 40) }

    private func heading(_ title: String) -> some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.glassSecondary)
            .accessibilityAddTraits(.isHeader)
    }

    private func row(
        _ title: String, detail: String, symbol: String,
        open: @escaping () -> Void, delete: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 0) {
            Button(action: open) {
                HStack(spacing: 14) {
                    Image(systemName: symbol)
                        .font(.title3)
                        .foregroundStyle(Theme.accent)
                        .frame(width: 26)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title).font(.body.weight(.medium)).foregroundStyle(Theme.text)
                        Text(detail).font(.subheadline).foregroundStyle(Theme.glassSecondary)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 58)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Menu {
                Button("Delete", systemImage: "trash", role: .destructive, action: delete)
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(Theme.glassSecondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Options for \(title)")
        }
    }
}
