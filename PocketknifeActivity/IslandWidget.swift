import ActivityKit
import SwiftUI
import WidgetKit

@main
struct PocketknifeWidgets: WidgetBundle {
    var body: some Widget {
        PairingActivityWidget()
        IslandWidget()
    }
}

/// What people made in the Dynamic Island tool.
struct IslandWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: IslandAttributes.self) { context in
            VStack(alignment: .leading, spacing: 10) {
                if context.state.layout == .journey || context.state.layout == .player {
                    HStack {
                        IslandTitle(content: context.state)
                        Spacer(minLength: 8)
                        IslandTrailing(content: context.state, isOver: context.isStale).font(.title3.weight(.bold))
                    }
                }
                if context.state.layout == .readings {
                    HStack { IslandLeading(content: context.state); Spacer(); IslandTrailing(content: context.state) }
                }
                IslandBody(content: context.state, isOver: context.isStale)
            }
            .padding(18)
            .foregroundStyle(.white)
            .activityBackgroundTint(Color(red: 0.055, green: 0.047, blue: 0.078))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { IslandTitle(content: context.state) }
                DynamicIslandExpandedRegion(.trailing) {
                    if context.state.layout == .journey || context.state.layout == .readings {
                        IslandTrailing(content: context.state, isOver: context.isStale).padding(.trailing, 6).frame(maxHeight: .infinity)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    IslandBody(content: context.state, isOver: context.isStale).padding(.horizontal, 6).padding(.bottom, 4)
                }
            } compactLeading: {
                IslandLeading(content: context.state)
            } compactTrailing: {
                IslandTrailing(content: context.state, isOver: context.isStale)
            } minimal: {
                IslandIcon(content: context.state, size: 22)
            }
            .keylineTint(context.state.tint)
        }
    }
}
