import SwiftUI

struct CheckupView: View {
    @State private var report = CheckupReport.load()
    @State private var running: CheckupTest?
    @State private var isAskingToReset = false
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        ToolPage(title: "Phone checkup") {
            summary
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: textSize.isAccessibilitySize ? 2 : 3), spacing: 10) {
                ForEach(CheckupTest.allCases) { test in
                    Button { running = test } label: { TestTile(test: test, entry: report.entry(for: test)) }.buttonStyle(.plain)
                }
            }
        } buttons: {
            if report != CheckupReport() {
                GlassRoundButton(symbol: "arrow.counterclockwise", label: "Start over") { isAskingToReset = true }
            }
        }
        .confirmationDialog("Forget the results so far?", isPresented: $isAskingToReset, titleVisibility: .visible) {
            Button("Start over", role: .destructive) { report = CheckupReport(); report.save() }
        }
        .fullScreenCover(item: $running) { test in
            TestRunner(test: test) { isGood, note in
                if let isGood {
                    report.note(test, isGood: isGood, note: note)
                    report.save()
                }
                running = nil
            }
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(report.title).font(.title3.bold()).foregroundStyle(Theme.text)
                Text(report.summary).font(.subheadline).foregroundStyle(Theme.secondary)
            }
            HStack(spacing: 4) {
                ForEach(CheckupTest.allCases) { test in
                    Capsule()
                        .fill(report.entry(for: test).map { $0.isGood ? Theme.fill : Theme.warning } ?? Theme.chip)
                        .frame(height: 8)
                }
            }
            .accessibilityHidden(true)
            if let next = report.left.first {
                Button(report.left.count == CheckupTest.allCases.count ? "Start" : "Continue") { running = next }.buttonStyle(MainButtonStyle())
            }
        }
        .padding(18)
        .card()
    }
}

private struct TestTile: View {
    let test: CheckupTest
    let entry: CheckupReport.Entry?

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: test.symbol)
                .font(.title3.weight(.semibold))
                .foregroundStyle(entry.map { $0.isGood ? Theme.accent : Theme.warning } ?? Theme.secondary)
                .frame(height: 26)
            Text(test.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(entry == nil ? Theme.secondary : Theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, minHeight: 84)
        .card(cornerRadius: 22)
        .overlay(alignment: .topTrailing) {
            if let entry {
                Group {
                    if entry.isGood { CheckBadge(size: 20) } else {
                        Image(systemName: "exclamationmark.circle.fill").resizable().symbolRenderingMode(.palette)
                            .foregroundStyle(.white, Theme.warning).frame(width: 20, height: 20)
                    }
                }
                .padding(9)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(test.title), \(entry.map { $0.isGood ? "works" : $0.note ?? "has a problem" } ?? "not tested yet")")
        .accessibilityAddTraits(.isButton)
    }
}

/// Shows the right test. `finish(nil, nil)` means that it was stopped without a result.
private struct TestRunner: View {
    let test: CheckupTest
    let finish: (Bool?, String?) -> Void

    var body: some View {
        switch test {
        case .screen: ScreenTest(finish: finish)
        case .touch: TouchTest(finish: finish)
        case .speakers: SpeakerTest(finish: finish)
        case .mics: MicrophoneTest(finish: finish)
        case .cameras: CameraTest(finish: finish)
        case .flash: FlashTest(finish: finish)
        case .vibration: VibrationTest(finish: finish)
        case .faceID: FaceTest(finish: finish)
        case .motion: MotionTest(finish: finish)
        case .compass: CompassTest(finish: finish)
        case .buttons: ButtonTest(finish: finish)
        case .gps: LocationTest(finish: finish)
        }
    }
}

// MARK: - Shared layout

/// Most tests look the same: what to do, something in the middle, and the answers below.
struct TestPage<Middle: View, Answers: View>: View {
    let test: CheckupTest
    let text: String
    let stop: () -> Void
    @ViewBuilder let middle: Middle
    @ViewBuilder let answers: Answers

    var body: some View {
        VStack(spacing: 20) {
            HStack {
                GlassRoundButton(symbol: "xmark", label: "Stop the test", action: stop)
                Spacer()
            }
            VStack(spacing: 8) {
                Text(test.title).font(.largeTitle.bold()).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                Text(text).foregroundStyle(Theme.glassSecondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            middle
            Spacer(minLength: 0)
            VStack(spacing: 10) { answers }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background.ignoresSafeArea())
    }
}

/// "Yes, it works" and the other one.
struct YesNo: View {
    var yes = "Yes"
    var no = "No"
    let answer: (Bool) -> Void

    var body: some View {
        Button(yes) { answer(true) }.buttonStyle(MainButtonStyle())
        Button(no) { answer(false) }.buttonStyle(MainButtonStyle(tint: Theme.chip, label: Theme.text))
    }
}

struct BigSymbol: View {
    let name: String
    var tint = Theme.accent

    var body: some View {
        Image(systemName: name)
            .font(.system(size: 76, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: 176, height: 176)
            .background(Theme.card, in: Circle())
            .accessibilityHidden(true)
    }
}
