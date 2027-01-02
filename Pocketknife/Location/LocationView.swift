import MapKit
import SwiftUI

/// The location changer: one map, with a panel for a spot, a route or saved places.
struct LocationView: View {
    @ObservedObject private var model = LocationModel.shared
    @ObservedObject private var connection = Connection.shared
    @StateObject private var search = PlaceSearch()
    @FocusState private var isSearching: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            LocationMap(model: model) { coordinate in
                // The first tap puts the keyboard away, like in every maps app.
                if isSearching { isSearching = false } else { model.tapped(coordinate) }
            }
            .ignoresSafeArea()

            VStack(spacing: 12) {
                HStack(spacing: 10) {
                    GlassRoundButton(symbol: "chevron.left", label: "Back to Tools") { dismiss() }
                    searchField
                }
                if isSearching, !search.suggestions.isEmpty {
                    suggestions
                } else {
                    TabSwitch(tab: $model.tab)
                }
                Spacer(minLength: 0)
                if !isSearching { panel.animation(.snappy, value: panelContents) }
            }
            .animation(.snappy, value: isSearching)
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 14)
        }
        .toolbar(.hidden, for: .navigationBar)
        .swipeBack { dismiss() }
        .onAppear { RealLocation.shared.start(for: .location) }
        .onDisappear { RealLocation.shared.stop(for: .location) }
        .alert("Location", isPresented: hasProblem) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.problem ?? "")
        }
    }

    /// Everything that makes a panel grow or shrink.
    private var panelContents: [Bool] {
        [model.selection == nil, model.isSelectionActive, model.isFaking, model.isOnRoute,
         model.isPickingStart, model.isRouting, model.path.isEmpty]
    }

    private var hasProblem: Binding<Bool> {
        Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })
    }

    @ViewBuilder
    private var panel: some View {
        switch model.tab {
        case .spot: SpotPanel(model: model)
        case .route: RoutePanel(model: model)
        case .saved: SavedPanel(model: model)
        }
    }

    // MARK: - Search

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").accessibilityHidden(true)
            TextField("Search a place", text: $search.text)
                .focused($isSearching)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .onSubmit {
                    guard !search.text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                    go { await search.bestPlace() }
                }
            if isSearching || !search.text.isEmpty {
                Button {
                    search.text = ""
                    isSearching = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Theme.glassSecondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.trailing, -14)
                .accessibilityLabel("Clear search")
            }
        }
        .font(.body)
        .foregroundStyle(Theme.text)
        .padding(.horizontal, 16)
        .frame(minHeight: 48)
        .glass(in: Capsule(), interactive: true)
        .onTapGesture { isSearching = true }
    }

    private var suggestions: some View {
        VStack(spacing: 0) {
            ForEach(search.suggestions) { suggestion in
                Button {
                    go { await search.place(for: suggestion) }
                } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(suggestion.title)
                            .font(.body.weight(.medium))
                            .foregroundStyle(Theme.text)
                        if !suggestion.subtitle.isEmpty {
                            Text(suggestion.subtitle)
                                .font(.subheadline)
                                .foregroundStyle(Theme.glassSecondary)
                        }
                    }
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if suggestion.id != search.suggestions.last?.id { Divider() }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 6)
        .glass(in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    private func go(to find: @escaping () async -> Place?) {
        isSearching = false
        Task {
            guard let place = await find() else {
                model.problem = "Couldn’t find that place. Check that you’re online and try again."
                return
            }
            search.text = ""
            model.choose(place, movingCamera: true)
        }
    }
}

private struct TabSwitch: View {
    @Binding var tab: LocationModel.Tab
    @Namespace private var selection

    var body: some View {
        HStack(spacing: 0) {
            item("Spot", symbol: "mappin", tab: .spot)
            item("Route", symbol: "point.topleft.down.to.point.bottomright.curvepath", tab: .route)
            item("Saved", symbol: "bookmark", tab: .saved)
        }
        .padding(4)
        .frame(maxWidth: 320)
        .glass(in: Capsule())
    }

    private func item(_ title: String, symbol: String, tab: LocationModel.Tab) -> some View {
        let isSelected = self.tab == tab
        return Button {
            withAnimation(.snappy) { self.tab = tab }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                Text(title)
            }
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .foregroundStyle(isSelected ? Theme.accent : Theme.text)
            .frame(maxWidth: .infinity, minHeight: 40)
            .background {
                if isSelected {
                    Capsule().fill(Theme.glassButton).matchedGeometryEffect(id: "selection", in: selection)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct LocationMap: View {
    @ObservedObject var model: LocationModel
    let onTap: (CLLocationCoordinate2D) -> Void

    @State private var camera: MapCameraPosition
    /// Follows the fake location, gliding between the updates of a route.
    @State private var fake: CLLocationCoordinate2D?

    init(model: LocationModel, onTap: @escaping (CLLocationCoordinate2D) -> Void) {
        self.model = model
        self.onTap = onTap
        _camera = State(initialValue: model.lastCamera.map { .camera($0) } ?? .userLocation(fallback: .automatic))
        _fake = State(initialValue: model.fakeCoordinate)
    }

    var body: some View {
        MapReader { proxy in
            Map(position: $camera) {
                if !model.isFaking { UserAnnotation() }

                if model.tab == .route {
                    if model.path.count > 1 {
                        MapPolyline(coordinates: model.path)
                            .stroke(Theme.fill, style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
                    }
                    if let start = model.start?.coordinate ?? model.path.first {
                        Annotation("Start", coordinate: start) { RouteEnd(isStart: true) }
                    }
                    if let end = model.end?.coordinate ?? model.path.last {
                        Annotation("End", coordinate: end) { RouteEnd(isStart: false) }
                    }
                } else if let selection = model.selection, !model.isSelectionActive {
                    Annotation(selection.name, coordinate: selection.coordinate, anchor: .bottom) { SpotPin() }
                }

                if let fake {
                    Annotation("You’re here", coordinate: fake) { LocationDot(color: Theme.fill) }
                }
                // Shows what the slider does before setting off.
                if model.tab == .route, !model.isOnRoute, model.player.progress > 0, let position = model.player.position {
                    Annotation("You’ll start here", coordinate: position) { LocationDot(color: Theme.fill) }
                }
            }
            .mapControls {}
            .onTapGesture { point in
                if let coordinate = proxy.convert(point, from: .local) { onTap(coordinate) }
            }
            .onMapCameraChange(frequency: .onEnd) { context in
                if !camera.followsUserLocation { model.lastCamera = context.camera }
            }
            .onChange(of: model.mapRequest) { _, request in
                guard let request else { return }
                withAnimation { camera = request.position }
            }
            .onChange(of: model.fakeCoordinate.map { [$0.latitude, $0.longitude] }, initial: true) {
                let new = model.fakeCoordinate
                withAnimation(Animation.following(from: fake, to: new)) { fake = new }
            }
        }
    }
}

private struct SpotPin: View {
    var body: some View {
        PinShape()
            .fill(Theme.fill)
            .overlay(PinShape().stroke(.white, lineWidth: 3))
            .overlay(alignment: .top) {
                Circle().fill(.white).frame(width: 15, height: 15).padding(.top, 14)
            }
            .frame(width: 44, height: 62)
            .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
    }
}

/// A round top that narrows to a point at the bottom.
private struct PinShape: Shape {
    func path(in rect: CGRect) -> Path {
        let radius = rect.width / 2
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.addCurve(
            to: CGPoint(x: rect.minX, y: rect.minY + radius),
            control1: CGPoint(x: rect.midX, y: rect.maxY),
            control2: CGPoint(x: rect.minX, y: rect.maxY - rect.height * 0.32)
        )
        path.addArc(
            center: CGPoint(x: rect.midX, y: rect.minY + radius), radius: radius,
            startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false
        )
        path.addCurve(
            to: CGPoint(x: rect.midX, y: rect.maxY),
            control1: CGPoint(x: rect.maxX, y: rect.maxY - rect.height * 0.32),
            control2: CGPoint(x: rect.midX, y: rect.maxY)
        )
        path.closeSubpath()
        return path
    }
}

private struct RouteEnd: View {
    let isStart: Bool

    var body: some View {
        Circle()
            .fill(isStart ? Color.white : Theme.fill)
            .frame(width: 14, height: 14)
            .padding(4)
            .background(isStart ? Theme.fill : .white, in: Circle())
            .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
    }
}
