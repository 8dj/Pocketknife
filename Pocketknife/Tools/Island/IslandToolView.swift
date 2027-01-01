import SwiftUI

struct IslandToolView: View {
    @ObservedObject private var model = IslandModel.shared
    @State private var edited: IslandKind?
    @State private var shown = IslandKind.delivery

    var body: some View {
        ToolPage(title: "Dynamic Island") {
            IslandPreview(content: model[shown].preview(of: shown)).id(shown)
            if let obstacle { ObstacleCard(obstacle: obstacle) }
            if let problem = model.problem {
                Label(problem, systemImage: "exclamationmark.circle.fill")
                    .foregroundStyle(Theme.warning)
                    .padding(.horizontal, 6)
                    .fixedSize(horizontal: false, vertical: true)
            }
            SectionLabel("Show in the island")
            VStack(spacing: 0) {
                ForEach(IslandKind.allCases) { kind in
                    SettingsRow(isLast: kind == IslandKind.allCases.last) { row(kind) }
                }
            }
            .card()
            FinePrint("Tap one to make it yours. Only you see these, and iOS takes them down after 8 hours. iPhones without a Dynamic Island show them on the Lock Screen.")
        }
        .sheet(item: $edited) { kind in
            IslandEditor(kind: kind, canStart: obstacle == nil)
        }
        .onAppear { shown = IslandKind.allCases.first { model.running.contains($0) } ?? .delivery }
    }

    private func row(_ kind: IslandKind) -> some View {
        HStack(spacing: 12) {
            Button {
                shown = kind
                edited = kind
            } label: {
                HStack(spacing: 14) {
                    ToolIcon(symbol: model[kind].symbol, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(kind.title).font(.body.weight(.semibold)).foregroundStyle(Theme.text)
                        Text(kind.subtitle).font(.subheadline).foregroundStyle(Theme.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Edit \(kind.title)")
            Toggle(kind.title, isOn: Binding(get: { model.running.contains(kind) }, set: { turn(kind, on: $0) }))
                .labelsHidden()
                .tint(Theme.fill)
                .disabled(obstacle != nil)
        }
        .padding(.vertical, 10)
    }

    private func turn(_ kind: IslandKind, on isOn: Bool) {
        shown = kind
        Task { if isOn { await model.start(kind) } else { await model.stop(kind) } }
    }

    private var obstacle: ObstacleCard.Obstacle? {
        LiveActivities.isPartInstalled ? (LiveActivities.canShow ? nil : .turnedOff) : .partMissing
    }
}

/// Why nothing can show up, and what helps.
private struct ObstacleCard: View {
    enum Obstacle { case partMissing, turnedOff }
    let obstacle: Obstacle

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "exclamationmark.circle.fill").font(.title3).foregroundStyle(.orange).accessibilityHidden(true)
                Text(
                    obstacle == .partMissing
                        ? "The app that signed Pocketknife left out the part that draws in the Dynamic Island, so nothing can show up there. Sign the Full version again, and keep its extensions."
                        : "Live Activities are off for Pocketknife, so nothing can show up."
                )
                .foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            }
            if obstacle == .turnedOff { Button("Open Settings") { SettingsLink.open(.thisApp) }.buttonStyle(MainButtonStyle()) }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

extension IslandSettings {
    /// A little way in, so the bar has something to show.
    func preview(of kind: IslandKind) -> IslandContent {
        let length = Double(max(1, minutes)) * 60
        return content(for: kind, start: .now.addingTimeInterval(kind == .timer ? 0 : -length * 0.45), at: .now)
    }
}
