import SwiftUI

struct BatteryView: View {
    @StateObject private var runner = FeedRunner()
    @State private var reading = BatteryReading.quick

    var body: some View {
        ToolPage(title: "Battery") {
            BatteryGauge(percent: reading.percent, isCharging: reading.isCharging)

            if let problem = runner.problem {
                ProblemCard(problem: problem) { runner.retry() }
            } else if runner.phase == .waiting {
                WaitingCard(text: "Asking your battery…")
            }

            if let health = reading.health, let full = reading.fullCharge, let design = reading.designCapacity {
                HealthCard(health: health, full: full, design: design)
            }
            if runner.phase == .live || reading.cycles != nil {
                SectionLabel("Right now")
                VStack(spacing: 0) {
                    ForEach(rows, id: \.title) { row in
                        ValueRow(title: row.title, value: row.value, isLast: row.title == rows.last?.title)
                    }
                }
                .card()
            }
        }
        .whileOpen(runner) {
            await runner.run({ BatteryFeed.readings() }) { new in
                withAnimation(.snappy) { reading = new }
            }
        }
    }

    private var rows: [(title: String, value: String)] {
        var rows: [(title: String, value: String)] = []
        if let watts = reading.watts {
            if reading.isCharging {
                rows.append(("Charging speed", Self.watts(watts)))
            } else if reading.isFull && reading.isPluggedIn {
                rows.append(("Charging", "Full"))
            } else if watts < 0 {
                rows.append(("Using", Self.watts(-watts)))
            }
        }
        if let charger = reading.chargerWatts, charger > 0 {
            rows.append((reading.isWireless ? "Wireless charger" : "Charger", "up to \(charger) W"))
        }
        if let temperature = reading.temperature {
            rows.append(("Temperature", Measurement(value: temperature, unit: UnitTemperature.celsius)
                .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0))))))
        }
        if let cycles = reading.cycles { rows.append(("Charge cycles", cycles.formatted())) }
        return rows
    }

    static func watts(_ watts: Double) -> String {
        "\(watts.formatted(.number.precision(.fractionLength(watts < 10 ? 1 : 0)))) W"
    }
}

extension BatteryReading {
    /// What iOS tells every app, shown until the full reading arrives.
    @MainActor static var quick: BatteryReading {
        let device = UIDevice.current
        device.isBatteryMonitoringEnabled = true
        var reading = BatteryReading()
        if device.batteryLevel >= 0 { reading.percent = Int((device.batteryLevel * 100).rounded()) }
        reading.isCharging = device.batteryState == .charging
        reading.isFull = device.batteryState == .full
        return reading
    }
}

/// A battery that fills up, with the number readable on both the full and the empty part.
private struct BatteryGauge: View {
    let percent: Int?
    let isCharging: Bool

    private var level: Double { Double(percent ?? 0) / 100 }
    private var tint: Color { level <= 0.2 && !isCharging ? Theme.bad : Theme.fill }

    var body: some View {
        HStack(spacing: 4) {
            ZStack(alignment: .leading) {
                label.foregroundStyle(Theme.text)
                GeometryReader { space in
                    let width = percent == nil ? 0 : max(28, space.size.width * level)
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 30, style: .continuous).fill(tint)
                            .frame(width: width)
                        label.foregroundStyle(.white)
                            .frame(width: space.size.width, height: space.size.height)
                            .mask(alignment: .leading) {
                                RoundedRectangle(cornerRadius: 30, style: .continuous).frame(width: width)
                            }
                    }
                }
            }
            .padding(8)
            .frame(height: 128)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 38, style: .continuous))
            Capsule().fill(Theme.card).frame(width: 7, height: 44)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(percent.map { "\($0) percent\(isCharging ? ", charging" : "")" } ?? "Battery level unknown")
    }

    private var label: some View {
        HStack {
            Text(percent.map { "\($0)%" } ?? "–")
                .font(.system(size: 56, weight: .bold))
                .monospacedDigit()
                .contentTransition(.numericText())
            Spacer()
            if isCharging { Image(systemName: "bolt.fill").font(.system(size: 30)) }
        }
        .padding(.horizontal, 26)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct HealthCard: View {
    let health: Int
    let full: Int
    let design: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Health").font(.title3.bold())
                Spacer()
                Text("\(health)%").font(.title.bold()).monospacedDigit()
            }
            .foregroundStyle(Theme.text)
            ProgressBar(value: Double(health) / 100)
            Text("Holds \(full.formatted()) of its original \(design.formatted()) mAh")
                .font(.subheadline)
                .foregroundStyle(Theme.secondary)
        }
        .padding(20)
        .card()
        .accessibilityElement(children: .combine)
    }
}
