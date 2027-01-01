import ActivityKit
import SwiftUI
import WidgetKit

/// The pairing code.
struct PairingActivityWidget: Widget {
    private let accent = Color(red: 0.725, green: 0.678, blue: 0.996)

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PairingActivityAttributes.self) { context in
            HStack(spacing: 14) {
                icon.font(.title2)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Pocketknife pairing code").font(.subheadline.weight(.semibold))
                    code(context.state.code, size: 32)
                }
                Spacer(minLength: 0)
            }
            .padding(18)
            .foregroundStyle(.white)
            .activityBackgroundTint(Color(red: 0.055, green: 0.047, blue: 0.078))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            icon
                            Text("Pocketknife pairing code").foregroundStyle(.white.opacity(0.85))
                        }
                        .font(.subheadline.weight(.semibold))
                        code(context.state.code, size: 42)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10)
                }
            } compactLeading: {
                icon
            } compactTrailing: {
                if let digits = context.state.code {
                    Text(PairingCode.spaced(digits))
                        .font(.subheadline.monospacedDigit().weight(.bold))
                        .foregroundStyle(accent)
                        .minimumScaleFactor(0.8)
                }
            } minimal: {
                icon
            }
        }
    }

    private var icon: some View {
        Image(systemName: "wrench.adjustable.fill").foregroundStyle(accent)
    }

    @ViewBuilder
    private func code(_ digits: String?, size: CGFloat) -> some View {
        if let digits {
            Text(PairingCode.spaced(digits))
                .font(.system(size: size, weight: .bold).monospacedDigit())
                .foregroundStyle(accent)
                .accessibilityLabel(digits.map(String.init).joined(separator: " "))
        } else {
            Text("Tap “Pair with Pocketknife” in Settings")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.7))
        }
    }
}
