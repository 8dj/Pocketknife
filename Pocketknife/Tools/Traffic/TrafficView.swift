import SwiftUI

struct TrafficView: View {
    private enum Shown { case apps, timeline }

    @ObservedObject private var recorder = TrafficRecorder.shared
    @State private var shown = Shown.apps
    @State private var opened: Set<String> = []
    @State private var shared: SharedFile?

    var body: some View {
        ToolPage(title: "App traffic") {
            if recorder.isSetUp || recorder.isListening { status } else { setup }
            if case .failed(let problem) = recorder.phase { ProblemCard(problem: problem) { Task { await recorder.start() } } }
            if recorder.count > 0 {
                HStack(spacing: 8) {
                    ChoiceChip(title: "Apps", isOn: shown == .apps) { shown = .apps }
                    ChoiceChip(title: "Timeline", isOn: shown == .timeline) { shown = .timeline }
                }
                switch shown {
                case .apps: apps
                case .timeline: timeline
                }
            } else if case .listening(let since) = recorder.phase {
                TimelineView(.periodic(from: since, by: 1)) { context in
                    WaitingCard(text: context.date.timeIntervalSince(since) < 12
                        ? "Open another app, then come back…" : "Nothing yet. Turn Wi-Fi off and on once, then open another app.")
                }
            }
            if recorder.isSetUp || recorder.isListening {
                FinePrint("It goes on while you use other apps, on this Wi-Fi but not on mobile data. What apps send stays encrypted: you see who talks to whom, not what they say. When it isn’t listening, your internet works as always.")
            }
        } buttons: {
            if recorder.count > 0 {
                GlassRoundButton(symbol: "square.and.arrow.up", label: "Save the list") { shared = recorder.table }
            }
        }
        .task { await recorder.watch() }
        .sheet(item: $shared) { ShareSheet(file: $0) }
    }

    // MARK: - The one setting it needs

    @ViewBuilder
    private var setup: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                ToolIcon(symbol: "arrow.up.arrow.down")
                VStack(alignment: .leading, spacing: 2) {
                    Text("One setting first").font(.title3.bold()).foregroundStyle(Theme.text)
                    Text("Once for each Wi-Fi you use it on").font(.subheadline).foregroundStyle(Theme.secondary)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            Text(verbatim: ProxyRules.address)
                .font(.body.monospaced())
                .foregroundStyle(Theme.text)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(Theme.chip, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            Button("Copy and open Settings") {
                UIPasteboard.general.string = ProxyRules.address
                SettingsLink.open(.wifi)
            }
            .buttonStyle(MainButtonStyle())
        }
        .padding(18)
        .card()
        StepList(title: "In Settings", steps: [
            "Open **Wi-Fi** and tap **ⓘ** next to your network",
            "At the bottom, tap **Configure Proxy**, then **Automatic**",
            "Paste the address into **URL**, tap **Save** and come back"
        ])
        FinePrint("Apps then send their connections through Pocketknife while it listens. When it doesn’t, your internet works as always. To undo it, set Configure Proxy back to Off.")
    }

    // MARK: - Listening

    private var status: some View {
        HStack(spacing: 14) {
            ToolIcon(symbol: recorder.isListening ? "record.circle" : "arrow.up.arrow.down")
                .symbolEffect(.pulse, isActive: recorder.isListening)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.title3.bold()).foregroundStyle(Theme.text)
                Text(subtitle).font(.subheadline).foregroundStyle(Theme.secondary).monospacedDigit()
            }
            Spacer(minLength: 0)
            Button(recorder.isListening ? "Stop" : "Start") {
                if recorder.isListening { recorder.stop() } else { Task { await recorder.start() } }
            }
            .buttonStyle(PillButtonStyle(isProminent: !recorder.isListening))
        }
        .padding(18)
        .card()
    }

    private var title: String {
        switch recorder.phase {
        case .listening: return "Listening"
        case .asleep: return "iOS paused it"
        case .idle where recorder.count > 0: return "Stopped"
        case .idle: return "Ready"
        case .failed: return "Stopped"
        }
    }

    private var subtitle: String {
        guard recorder.count > 0 else { return recorder.isListening ? "Waiting for your apps" : "See which apps talk to whom" }
        return "\(recorder.apps.count == 1 ? "1 app" : "\(recorder.apps.count) apps") · \(Self.size(recorder.bytes))"
    }

    @ViewBuilder
    private var apps: some View {
        VStack(spacing: 0) {
            ForEach(recorder.apps) { app in
                TrafficRow(app: app, isOpen: opened.contains(app.id), isLast: app.id == recorder.apps.last?.id) {
                    withAnimation(.snappy) { opened.formSymmetricDifference([app.id]) }
                }
            }
        }
        .card()
        if recorder.apps.contains(where: { $0.trackers > 0 }) {
            NavigationLink { BlockerView() } label: {
                LinkLabel(title: "Block ad trackers").padding(.horizontal, 20).card()
            }
            .buttonStyle(.plain)
        }
    }

    private var timeline: some View {
        LazyVStack(spacing: 0) {
            ForEach(recorder.visits) { visit in
                SettingsRow(isLast: visit.id == recorder.visits.last?.id) { row(visit) }
            }
        }
        .card()
    }

    private func row(_ visit: TrafficLog.Visit) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(visit.host).font(.body.weight(.semibold)).foregroundStyle(Theme.text).lineLimit(1).truncationMode(.middle)
                Text(recorder.name(of: visit.app) + (visit.isEncrypted ? "" : ", not encrypted"))
                    .font(.footnote)
                    .foregroundStyle(visit.isEncrypted ? Theme.secondary : Theme.warning)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 2) {
                Text(visit.start, format: .dateTime.hour().minute().second())
                Text(Self.size(visit.bytes))
            }
            .font(.footnote)
            .foregroundStyle(Theme.secondary)
            .monospacedDigit()
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }

    static func size(_ bytes: UInt64) -> String {
        Int64(clamping: bytes).formatted(.byteCount(style: .file))
    }
}

private struct TrafficRow: View {
    let app: TrafficRecorder.App
    let isOpen: Bool
    let isLast: Bool
    let toggle: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: toggle) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(app.name).fontWeight(.semibold).foregroundStyle(Theme.text).lineLimit(1)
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
                        Text(place.id).lineLimit(1).truncationMode(.middle).foregroundStyle(Theme.glassSecondary)
                        Spacer(minLength: 12)
                        Text(place.isTracker ? "Ad tracker" : TrafficView.size(place.bytes))
                            .font(.footnote.weight(place.isTracker ? .semibold : .regular))
                            .foregroundStyle(place.isTracker ? Theme.warning : Theme.secondary)
                            .monospacedDigit()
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
