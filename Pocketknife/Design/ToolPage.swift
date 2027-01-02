import SwiftUI

/// The frame around every tool: the way back and its buttons float on top, everything else scrolls.
struct ToolPage<Content: View, Buttons: View>: View {
    let title: String
    var backLabel = "Back to Tools"
    @ViewBuilder let content: Content
    @ViewBuilder let buttons: Buttons
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(title)
                    .font(.largeTitle.bold())
                    .foregroundStyle(Theme.text)
                    .padding(.leading, 4)
                    .accessibilityAddTraits(.isHeader)
                content
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.immediately)
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack(spacing: 10) {
                GlassRoundButton(symbol: "chevron.left", label: backLabel) { dismiss() }
                Spacer()
                buttons
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
        }
        .background(Theme.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .swipeBack { dismiss() }
    }
}

extension ToolPage where Buttons == EmptyView {
    init(title: String, backLabel: String = "Back to Tools", @ViewBuilder content: () -> Content) {
        self.init(title: title, backLabel: backLabel, content: content, buttons: { EmptyView() })
    }
}

/// The small heading above a card.
struct SectionLabel: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.secondary)
            .padding(.leading, 20)
            .padding(.bottom, -6)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Small print under a card.
struct FinePrint: View {
    let text: LocalizedStringKey

    init(_ text: LocalizedStringKey) { self.text = text }

    var body: some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(Theme.secondary)
            .padding(.horizontal, 20)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A name on the left and its value on the right, inside a card.
struct ValueRow: View {
    let title: String
    let value: String
    var isLast = false

    var body: some View {
        SettingsRow(isLast: isLast) {
            HStack(spacing: 12) {
                Text(title).foregroundStyle(Theme.text)
                Spacer(minLength: 0)
                Text(value)
                    .foregroundStyle(Theme.secondary)
                    .monospacedDigit()
                    .multilineTextAlignment(.trailing)
            }
            .padding(.vertical, 8)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A bar that is filled from the left. `value` goes from 0 to 1.
struct ProgressBar: View {
    let value: Double
    var tint = Theme.fill

    var body: some View {
        GeometryReader { space in
            Capsule().fill(Theme.chip)
            Capsule().fill(tint).frame(width: max(0, min(1, value)) * space.size.width)
        }
        .frame(height: 9)
        .accessibilityHidden(true)
    }
}

/// What went wrong, with a way to try again.
struct ProblemCard: View {
    let problem: Problem
    let retry: () -> Void
    @State private var didCopy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "exclamationmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.orange)
                    .accessibilityHidden(true)
                Text(problem.message)
                    .foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button("Try again", action: retry).buttonStyle(MainButtonStyle())
            Button(didCopy ? "Copied" : "Copy details for a bug report") {
                UIPasteboard.general.string = problem.report
                didCopy = true
            }
            .font(.subheadline)
            .foregroundStyle(Theme.accent)
            .frame(maxWidth: .infinity, minHeight: 32)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

struct WaitingCard: View {
    let text: String

    var body: some View {
        HStack(spacing: 12) {
            ProgressView()
            Text(text).foregroundStyle(Theme.secondary)
        }
        .padding(18)
        .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
        .card()
        .accessibilityElement(children: .combine)
    }
}

/// An error in words for the person, and in detail for whoever has to fix it.
struct Problem: Equatable {
    let message: String
    let report: String

    /// `log` is what was going on before it, and `message` replaces words that say too little.
    init(_ error: Error, log: [String]? = nil, message: String? = nil) {
        self.message = message ?? error.localizedDescription
        let history = log.map { "\n" + $0.suffix(60).joined(separator: "\n") } ?? ""
        report = "Pocketknife \(AppInfo.version), \(DeviceInfo.identifier), \(DeviceInfo.system)\n\(String(describing: error))\(history)"
    }
}
