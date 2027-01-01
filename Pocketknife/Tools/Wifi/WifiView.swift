import SwiftUI

@MainActor
final class WifiModel: ObservableObject {
    @Published private(set) var result = SpeedTest.Result()
    @Published private(set) var step: SpeedTest.Step?
    @Published private(set) var problem: String?
    @Published private(set) var devices: [NetworkDevice] = []
    @Published private(set) var isLooking = false
    @Published private(set) var isOnWifi = true
    private var test: Task<Void, Never>?

    func startTest() {
        guard step == nil else { return }
        problem = nil
        result = SpeedTest.Result()
        step = .ping
        test = Task {
            do {
                result = try await SpeedTest().run { [weak self] step, value in
                    guard let self, self.step != nil else { return }
                    self.step = step
                    switch step {
                    case .ping: self.result.ping = value
                    case .download: self.result.download = value ?? self.result.download
                    case .upload: self.result.upload = value ?? self.result.upload
                    }
                }
            } catch is CancellationError {
            } catch {
                problem = isOnWifi ? "The test was cut off. Check that the Wi-Fi has internet, then try again." : "Connect to Wi-Fi first."
            }
            step = nil
        }
    }

    func stop() {
        test?.cancel()
        step = nil
    }

    func findDevices() async {
        #if targetEnvironment(simulator)
        if SimulatedPhone.isOn {
            devices = SimulatedPhone.devices
            return
        }
        #endif
        guard let wifi = NetworkScanner.wifi() else {
            isOnWifi = false
            return
        }
        isOnWifi = true
        isLooking = true
        defer { isLooking = false }
        for await list in NetworkScanner.devices(on: wifi) { devices = list }
    }
}

struct WifiView: View {
    @StateObject private var model = WifiModel()
    @State private var search = 0

    var body: some View {
        ToolPage(title: "Wi-Fi check") {
            speed
            HStack {
                SectionLabel(devicesTitle)
                Spacer()
                if model.isLooking { ProgressView().controlSize(.small).padding(.trailing, 20) }
            }
            if !model.devices.isEmpty {
                VStack(spacing: 0) {
                    ForEach(model.devices) { DeviceRow(device: $0, isLast: $0.id == model.devices.last?.id) }
                }
                .card()
            }
            if !model.isLooking {
                Button("Look again") { search += 1 }
                    .font(.body.weight(.medium))
                    .foregroundStyle(Theme.accent)
                    .padding(.leading, 20)
                    .frame(minHeight: 44)
            }
            if !model.isOnWifi { FinePrint("Connect to Wi-Fi to see who else is on it.") }
        }
        .task(id: search) { await model.findDevices() }
        .onDisappear { model.stop() }
    }

    private var devicesTitle: String {
        switch model.devices.count {
        case 0: return model.isLooking ? "Looking for devices…" : "Devices"
        case 1: return "1 device on this Wi-Fi"
        default: return "\(model.devices.count) devices on this Wi-Fi"
        }
    }

    private var speed: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Download").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(model.result.download.map(SpeedMeter.text) ?? "–")
                    .font(.system(size: 56, weight: .bold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(Theme.text)
                Text("Mbps").font(.title3.weight(.semibold)).foregroundStyle(Theme.secondary)
            }
            .accessibilityElement(children: .combine)
            Text(verdict).font(.subheadline).foregroundStyle(model.problem == nil ? Theme.secondary : Theme.warning)
            HStack {
                small("Upload", model.result.upload.map(SpeedMeter.text), "Mbps")
                small("Ping", model.result.ping.map { String(Int($0.rounded())) }, "ms")
            }
            .padding(.top, 12)
            Button(action: model.startTest) {
                if let step = model.step {
                    HStack(spacing: 10) {
                        ProgressView().tint(.white)
                        Text(step == .ping ? "Connecting…" : step == .download ? "Testing download…" : "Testing upload…")
                    }
                } else {
                    Text(model.result.download == nil ? "Test the speed" : "Test again")
                }
            }
            .buttonStyle(MainButtonStyle())
            .disabled(model.step != nil)
            .padding(.top, 12)
        }
        .padding(20)
        .card()
    }

    private var verdict: String {
        if let problem = model.problem { return problem }
        guard let download = model.result.download, model.step != .download else {
            return model.step == nil ? "Takes 15 seconds and up to a few hundred MB" : "Measuring…"
        }
        return SpeedMeter.verdict(download: download)
    }

    private func small(_ title: String, _ value: String?, _ unit: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(value ?? "–").font(.title3.bold()).monospacedDigit().foregroundStyle(Theme.text)
                Text(unit).foregroundStyle(Theme.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private extension SpeedMeter {
    static func text(_ speed: Double) -> String { speed.formatted(.number.precision(.fractionLength(speed < 10 ? 1 : 0))) }
}

private struct DeviceRow: View {
    let device: NetworkDevice
    let isLast: Bool

    var body: some View {
        SettingsRow(isLast: isLast) {
            HStack(spacing: 14) {
                Image(systemName: symbol).foregroundStyle(Theme.accent).frame(width: 26).accessibilityHidden(true)
                Text(device.name).foregroundStyle(Theme.text).lineLimit(1)
                Spacer(minLength: 8)
                Text(device.address).font(.subheadline.monospacedDigit()).foregroundStyle(Theme.secondary).textSelection(.enabled)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var symbol: String {
        switch device.kind {
        case .router: return "wifi.router"
        case .thisPhone, .phone: return "iphone"
        case .tv: return "tv"
        case .speaker: return "hifispeaker"
        case .printer: return "printer"
        case .computer: return "desktopcomputer"
        case .home: return "house"
        case .unknown: return "questionmark.circle"
        }
    }
}
