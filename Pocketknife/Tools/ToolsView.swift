import MapKit
import SwiftUI

struct ToolsView: View {
    let openSettings: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                HStack {
                    Text("Tools")
                        .font(.largeTitle.bold())
                        .foregroundStyle(Theme.text)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    StatusPill(action: openSettings)
                }
                .padding(.leading, 4)

                LocationCard()
                ToolGrid()
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
        .background(Theme.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        // Each page is only made when somebody opens it.
        .navigationDestination(for: Tool.self) { $0.page }
    }
}

/// Says at a glance whether the tools can work. Tapping it opens the details.
private struct StatusPill: View {
    let action: () -> Void
    @ObservedObject private var connection = Connection.shared

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                icon
                Text(title)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.text)
            .padding(.leading, 12)
            .padding(.trailing, 16)
            .frame(minHeight: 44)
            .background(Theme.card, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens connection settings")
    }

    @ViewBuilder
    private var icon: some View {
        switch connection.state {
        case .ready:
            CheckBadge(size: 20)
        case .connecting, .installing:
            ProgressView().controlSize(.small)
        case .notPaired, .failed:
            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
        }
    }

    private var title: String {
        switch connection.state {
        case .ready: return "Ready"
        case .connecting: return "Connecting"
        case .installing: return "Getting ready"
        case .notPaired: return "Not paired"
        case .failed: return "Not connected"
        }
    }
}

private struct LocationCard: View {
    /// Not @AppStorage, which skips animations.
    @State private var isMapShown = Preferences.isMapShown
    @ObservedObject private var model = LocationModel.shared
    @ObservedObject private var real = RealLocation.shared
    private let mapHeight: CGFloat = 330

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                NavigationLink {
                    LocationView()
                } label: {
                    HStack(spacing: 14) {
                        ToolIcon(symbol: "mappin")
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Location")
                                .font(.title2.bold())
                                .foregroundStyle(Theme.text)
                            Text("Put your iPhone anywhere")
                                .font(.subheadline)
                                .foregroundStyle(Theme.secondary)
                        }
                        Spacer(minLength: 8)
                    }
                    .padding(.leading, 18)
                    .frame(minHeight: 92)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button(action: showOrHideMap) {
                    Image(systemName: "chevron.down")
                        .rotationEffect(.degrees(isMapShown ? 180 : 0))
                }
                .buttonStyle(RoundButtonStyle())
                .padding(.trailing, 16)
                .accessibilityLabel(isMapShown ? "Hide map" : "Show map")
            }

            NavigationLink {
                LocationView()
            } label: {
                MapPreview(coordinate: model.fakeCoordinate ?? real.coordinate, isFake: model.isFaking)
                    .frame(height: mapHeight)
                    .overlay(alignment: .topLeading) { status.padding(14) }
                    // The map itself ignores touches, so the link needs its own shape to be tappable.
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open Location")
            // The map keeps its size and is covered up, so it doesn't reload or stretch on the way.
            .frame(height: isMapShown ? mapHeight : 0, alignment: .top)
            .clipped()
            .opacity(isMapShown ? 1 : 0)
            .allowsHitTesting(isMapShown)
            .accessibilityHidden(!isMapShown)
        }
        .card(cornerRadius: 30)
        .onAppear { if isMapShown { real.start(for: .tools) } }
        .onDisappear { real.stop(for: .tools) }
    }

    private func showOrHideMap() {
        let show = !isMapShown
        withAnimation(.snappy(duration: 0.4)) { isMapShown = show }
        Preferences.isMapShown = show
        if show { real.start(for: .tools) } else { real.stop(for: .tools) }
    }

    private var status: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(model.isFaking ? Theme.accent : .blue)
                .frame(width: 8, height: 8)
            Text(statusText).lineLimit(1)
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(Theme.text)
        .padding(.horizontal, 13)
        .frame(minHeight: 36)
        .glass(in: Capsule())
    }

    private var statusText: String {
        if let place = model.fakePlace { return place.name }
        if model.isOnRoute { return "On a route" }
        if real.isDenied { return "Location access is off" }
        return real.coordinate == nil ? "Finding you…" : "Real location"
    }
}

/// The colored square every tool gets, each with its own symbol.
struct ToolIcon: View {
    let symbol: String
    var size: CGFloat = 52

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Theme.fill, in: RoundedRectangle(cornerRadius: size * 0.31, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// A still map. It only shows where the iPhone is, and can't be dragged.
private struct MapPreview: View {
    let coordinate: CLLocationCoordinate2D?
    let isFake: Bool
    @State private var camera: MapCameraPosition = .automatic
    @State private var shown: CLLocationCoordinate2D?

    var body: some View {
        Map(position: $camera, interactionModes: [])
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .mapControls {}
            .allowsHitTesting(false)
            .overlay {
                // Always the middle of the map, so the map glides under it on a route.
                if coordinate != nil { LocationDot(color: isFake ? Theme.fill : .blue) }
            }
            .onChange(of: coordinate.map { [$0.latitude, $0.longitude] }, initial: true) {
                defer { shown = coordinate }
                guard let coordinate else { return }
                withAnimation(Animation.following(from: shown, to: coordinate)) {
                    camera = .camera(MapCamera(centerCoordinate: coordinate, distance: 3_000))
                }
            }
    }
}

extension Animation {
    /// A route moves once a second, so short steps take just as long. Far ones are jumps.
    static func following(from old: CLLocationCoordinate2D?, to new: CLLocationCoordinate2D?) -> Animation? {
        guard let old, let new, RouteGeometry.distance(from: old, to: new) < 1_000 else { return nil }
        return .linear(duration: 1)
    }
}

struct LocationDot: View {
    let color: Color

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 17, height: 17)
            .padding(3.5)
            .background(.white, in: Circle())
            .padding(18)
            .background(color.opacity(0.18), in: Circle())
    }
}
