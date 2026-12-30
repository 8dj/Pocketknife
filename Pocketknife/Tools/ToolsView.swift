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
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
        .background(Theme.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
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
    @AppStorage(Preferences.Key.mapShown) private var isMapShown = true
    @ObservedObject private var model = LocationModel.shared
    @ObservedObject private var real = RealLocation.shared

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

                Button {
                    withAnimation(.snappy) { isMapShown.toggle() }
                } label: {
                    Image(systemName: "chevron.down")
                        .rotationEffect(.degrees(isMapShown ? 180 : 0))
                }
                .buttonStyle(RoundButtonStyle())
                .padding(.trailing, 16)
                .accessibilityLabel(isMapShown ? "Hide map" : "Show map")
            }

            if isMapShown {
                NavigationLink {
                    LocationView()
                } label: {
                    MapPreview(coordinate: model.fakeCoordinate ?? real.coordinate, isFake: model.isFaking)
                        .frame(height: 330)
                        .overlay(alignment: .topLeading) { status.padding(14) }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open Location")
                .transition(.opacity)
                .onAppear { real.start() }
            }
        }
        .card(cornerRadius: 30)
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
        return real.isDenied ? "Location access is off" : "Real location"
    }
}

/// The colored square every tool gets, each with its own symbol.
struct ToolIcon: View {
    let symbol: String

    var body: some View {
        Image(systemName: symbol)
            .font(.title2.weight(.semibold))
            .foregroundStyle(.white)
            .frame(width: 52, height: 52)
            .background(Theme.fill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// A still map. It only shows where the iPhone is, and can't be dragged.
private struct MapPreview: View {
    let coordinate: CLLocationCoordinate2D?
    let isFake: Bool
    @State private var camera: MapCameraPosition = .automatic

    var body: some View {
        Map(position: $camera, interactionModes: []) {
            if let coordinate {
                Annotation("", coordinate: coordinate) {
                    LocationDot(color: isFake ? Theme.fill : .blue)
                }
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .mapControls {}
        .allowsHitTesting(false)
        .onChange(of: coordinate.map { [$0.latitude, $0.longitude] }, initial: true) {
            guard let coordinate else { return }
            camera = .camera(MapCamera(centerCoordinate: coordinate, distance: 3_000))
        }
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
