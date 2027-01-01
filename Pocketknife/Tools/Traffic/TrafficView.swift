import SwiftUI

struct TrafficView: View {
    @StateObject private var model = TrafficModel()
    @StateObject private var runner = FeedRunner()
    @State private var opened: Set<Int> = []

    var body: some View {
        ToolPage(title: "App traffic") {
            summary
            if let problem = runner.problem {
                ProblemCard(problem: problem) { runner.retry() }
            }
            if !model.apps.isEmpty {
                VStack(spacing: 0) {
                    ForEach(model.apps) { app in
                        TrafficRow(app: app, isOpen: opened.contains(app.id), isLast: app.id == model.apps.last?.id) {
                            withAnimation(.snappy) { opened.formSymmetricDifference([app.id]) }
                        }
                    }
                }
                .card()
                NavigationLink { BlockerView() } label: {
                    LinkLabel(title: "Block ad trackers").padding(.horizontal, 20).card()
                }
                .buttonStyle(.plain)
                FinePrint("Ad trackers are recognized by their address, which is a good guess but not proof.")
            }
        } buttons: {
            GlassRoundButton(
                symbol: model.isPaused ? "play.fill" : "pause.fill", label: model.isPaused ? "Continue" : "Pause"
            ) { model.isPaused.toggle() }
        }
        .whileOpen(runner) { await model.watch(runner) }
    }

    private var summary: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(headline).font(.title3.bold()).foregroundStyle(Theme.text)
                Text("\(Self.size(model.lastMinute)) in the last minute")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
                    .monospacedDigit()
            }
            Spacer()
            Image(systemName: "arrow.up.arrow.down")
                .font(.title2.weight(.semibold))
                .foregroundStyle(Theme.accent)
                .accessibilityHidden(true)
        }
        .padding(20)
        .card()
        .accessibilityElement(children: .combine)
    }

    private var headline: String {
        switch model.apps.count {
        case 0: return runner.phase == .live ? "Nothing is online" : "Listening…"
        case 1: return "1 app is online"
        default: return "\(model.apps.count) apps are online"
        }
    }

    static func size(_ bytes: UInt64) -> String {
        Int64(clamping: bytes).formatted(.byteCount(style: .file))
    }
}

private struct TrafficRow: View {
    let app: TrafficModel.App
    let isOpen: Bool
    let isLast: Bool
    let toggle: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: toggle) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(app.name).fontWeight(.semibold).foregroundStyle(Theme.text)
                        Text(summary)
                            .font(.subheadline)
                            .foregroundStyle(app.trackers > 0 ? Theme.warning : Theme.secondary)
                    }
                    Spacer()
                    Text(TrafficView.size(app.bytes)).foregroundStyle(Theme.secondary).monospacedDigit()
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(Theme.secondary)
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 64)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(isOpen ? "Hides the places" : "Shows the places")

            if isOpen {
                ForEach(app.places) { place in
                    HStack {
                        Text(place.name).lineLimit(1).truncationMode(.middle).foregroundStyle(Theme.glassSecondary)
                        Spacer(minLength: 12)
                        if place.isTracker {
                            Text("Ad tracker").font(.footnote.weight(.semibold)).foregroundStyle(Theme.warning)
                        }
                    }
                    .font(.subheadline)
                    .frame(minHeight: 32)
                }
                Color.clear.frame(height: 10)
            }
        }
        .padding(.trailing, 18)
        .overlay(alignment: .bottom) { if !isLast { Theme.line.frame(height: 1) } }
        .padding(.leading, 20)
    }

    private var summary: String {
        let places = app.places.count == 1 ? "1 place" : "\(app.places.count) places"
        switch app.trackers {
        case 0: return places
        case 1: return "\(places), 1 ad tracker"
        default: return "\(places), \(app.trackers) ad trackers"
        }
    }
}
