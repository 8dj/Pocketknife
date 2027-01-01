import Charts
import SwiftUI

struct PerformanceView: View {
    @StateObject private var model = PerformanceModel()
    @StateObject private var runner = FeedRunner()

    var body: some View {
        ToolPage(title: "Performance") {
            ProcessorCard(history: model.history)

            HStack(spacing: 12) {
                NumberCard(
                    title: "Memory",
                    value: model.memoryUsed?.formatted(.number.precision(.fractionLength(1))) ?? "–",
                    unit: "of \(SystemLoad.memoryTotal) GB"
                )
                NumberCard(title: "Frames", value: model.frames.map(String.init) ?? "–", unit: "a second")
            }

            OverlayRow()

            if let problem = runner.problem {
                ProblemCard(problem: problem) { runner.retry() }
            } else {
                busiest
            }
        }
        .task { await model.watchSystem() }
        .whileOpen(runner) {
            async let frames: Void = model.watchFrames()
            await model.watchProcesses(runner)
            await frames
        }
    }

    private var busiest: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Using the most")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.secondary)
                .padding(.horizontal, 20)
                .padding(.top, 16)
            if model.busiest.isEmpty {
                Text(runner.phase == .waiting ? "Asking your iPhone…" : "Nothing much right now")
                    .foregroundStyle(Theme.secondary)
                    .frame(minHeight: 52)
                    .padding(.horizontal, 20)
            }
            ForEach(model.busiest) { row in
                ValueRow(title: row.name, value: "\(row.percent)%", isLast: row.id == model.busiest.last?.id)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

private struct ProcessorCard: View {
    let history: [Double]

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Processor")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.secondary)
            HStack(alignment: .firstTextBaseline) {
                Text(history.last.map { "\(Int($0.rounded()))%" } ?? "–")
                    .font(.system(size: 34, weight: .bold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(Theme.text)
                Spacer()
                Text("Last minute").font(.footnote).foregroundStyle(Theme.secondary)
            }
            chart.frame(height: 92).padding(.top, 8)
        }
        .padding(18)
        .card()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Processor")
        .accessibilityValue(history.last.map { "\(Int($0.rounded())) percent" } ?? "Not known yet")
    }

    private var chart: some View {
        Chart(Array(history.enumerated()), id: \.offset) { point in
            // The newest value sits at the right edge and the line grows to the left.
            let second = point.offset - history.count + 1
            AreaMark(x: .value("Second", second), y: .value("Percent", point.element))
                .foregroundStyle(Theme.fill.opacity(0.16))
            LineMark(x: .value("Second", second), y: .value("Percent", point.element))
                .foregroundStyle(Theme.fill)
                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
        }
        .chartXScale(domain: -59...0)
        .chartYScale(domain: 0...100)
        .chartXAxis(.hidden)
        .chartYAxis {
            AxisMarks(values: [0, 50]) { AxisGridLine().foregroundStyle(Theme.line) }
        }
    }
}

struct NumberCard: View {
    let title: String
    let value: String
    let unit: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(value)
                    .font(.title.bold())
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(Theme.text)
                Text(unit).foregroundStyle(Theme.secondary).minimumScaleFactor(0.7).lineLimit(1)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .accessibilityElement(children: .combine)
    }
}
