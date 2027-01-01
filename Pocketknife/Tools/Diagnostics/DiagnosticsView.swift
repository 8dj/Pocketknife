import SwiftUI

struct DiagnosticsView: View {
    @StateObject private var runner = FeedRunner()
    @State private var battery = BatteryReading()
    @State private var facts = DeviceFacts()
    @State private var heat = ProcessInfo.processInfo.thermalState
    @State private var shared: SharedFile?

    struct Fact: Identifiable {
        let title: String
        let value: String
        /// Identifies this one iPhone, so it stays out of shared reports.
        var isPrivate = false
        var id: String { title }
    }

    struct Group: Identifiable {
        let title: String
        let facts: [Fact]
        var id: String { title }
    }

    var body: some View {
        ToolPage(title: "Deep diagnostics") {
            if let problem = runner.problem {
                ProblemCard(problem: problem) { runner.retry() }
            } else if runner.phase == .waiting {
                WaitingCard(text: "Asking your iPhone…")
            }
            ForEach(groups) { group in
                SectionLabel(group.title)
                VStack(spacing: 0) {
                    ForEach(group.facts) { fact in
                        ValueRow(title: fact.title, value: fact.value, isLast: fact.id == group.facts.last?.id)
                            .contextMenu {
                                Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = fact.value }
                            }
                    }
                }
                .card()
            }
            FinePrint("Only read, never changed. Shared reports leave out the serial numbers and addresses.")
        } buttons: {
            GlassRoundButton(symbol: "square.and.arrow.up", label: "Share a report") {
                shared = SharedFile(name: "iPhone report.txt", data: Data(report.utf8))
            }
        }
        .whileOpen(runner) {
            async let rest: Void = readFacts()
            await runner.run({ BatteryFeed.readings() }) { battery = $0 }
            await rest
        }
        .onReceive(NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification).receive(on: DispatchQueue.main)) { _ in
            heat = ProcessInfo.processInfo.thermalState
        }
        .sheet(item: $shared) { ShareSheet(file: $0) }
    }

    private func readFacts() async {
        guard (try? await Connection.shared.requireReady()) != nil, let new = try? await DeviceFacts.current() else { return }
        facts = new
    }

    private var groups: [Group] {
        func fact(_ title: String, _ value: String?, isPrivate: Bool = false) -> Fact? {
            value.map { Fact(title: title, value: $0, isPrivate: isPrivate) }
        }
        let disk = try? URL.homeDirectory.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey])
        let total = disk?.volumeTotalCapacity.map { Int64($0).formatted(.byteCount(style: .file)) }
        let free = disk?.volumeAvailableCapacityForImportantUsage.map { $0.formatted(.byteCount(style: .file)) }
        return [
            Group(title: "Battery", facts: [
                fact("Full charge", battery.fullCharge.map { "\($0.formatted()) mAh" }),
                fact("Design capacity", battery.designCapacity.map { "\($0.formatted()) mAh" }),
                fact("Cycles", battery.cycles?.formatted()),
                fact("Temperature", battery.temperature.map { "\($0.formatted(.number.precision(.fractionLength(1)))) °C" }),
                fact("Voltage", battery.voltage.map { "\($0.formatted(.number.precision(.fractionLength(2)))) V" }),
                fact("Serial number", battery.serial, isPrivate: true)
            ].compactMap { $0 }),
            Group(title: "This iPhone", facts: [
                fact("Model", DeviceInfo.code.map { "\(DeviceInfo.name) (\($0))" } ?? DeviceInfo.name),
                fact("Model number", facts.modelNumber),
                fact("Chip", DeviceFacts.chip(for: DeviceInfo.identifier)),
                fact("Board", facts.hardware),
                fact("Memory", "\(SystemLoad.memoryTotal) GB"),
                fact("Storage", total),
                fact("Free", free),
                fact("Heat", heatText),
                fact("On since", DeviceFacts.started?.formatted(.relative(presentation: .numeric))),
                fact("Device serial", facts.serial, isPrivate: true)
            ].compactMap { $0 }),
            Group(title: "Software", facts: [
                fact("System", "\(DeviceInfo.system)\(facts.build.map { " (\($0))" } ?? "")"),
                fact("Bootloader", facts.bootloader),
                fact("Modem", facts.modem),
                fact("Activated", facts.isActivated.map { $0 ? "Yes" : "No" }),
                fact("Wi-Fi address", facts.wifiAddress, isPrivate: true),
                fact("Bluetooth address", facts.bluetoothAddress, isPrivate: true)
            ].compactMap { $0 })
        ].filter { !$0.facts.isEmpty }
    }

    private var heatText: String {
        switch heat {
        case .nominal: return "Cool"
        case .fair: return "A little warm"
        case .serious: return "Hot, slowed down"
        case .critical: return "Too hot"
        @unknown default: return "Unknown"
        }
    }

    private var report: String {
        groups.map { group in
            ([group.title] + group.facts.filter { !$0.isPrivate }.map { "  \($0.title): \($0.value)" }).joined(separator: "\n")
        }
        .joined(separator: "\n\n")
    }
}
