import Foundation

/// Whether the app can reach the iPhone's developer services. The Ready pill, Settings
/// and setup all read from here.
@MainActor
final class Connection: ObservableObject {
    static let shared = Connection()

    enum State: Equatable {
        case notPaired
        case connecting
        case installing
        case ready
        case failed(String)

        var isBusy: Bool { self == .connecting || self == .installing }
    }

    @Published private(set) var state: State = .notPaired
    @Published private(set) var isPaired = PairingFile.exists
    @Published private(set) var isVPNOn = DeviceInfo.isVPNOn

    private let queue = DispatchQueue(label: "pocketknife.connection", qos: .userInitiated)
    private var attempt: Task<Void, Never>?
    /// What the last check was based on, to notice when the VPN changes after it.
    private var didSeeVPN = false

    private init() {}

    /// Checks everything again. Safe to call often: a check that is running is reused.
    @discardableResult
    func check() -> Task<Void, Never> {
        #if targetEnvironment(simulator)
        if SimulatedPhone.isOn {
            (isPaired, isVPNOn, state) = (true, true, .ready)
            return Task {}
        }
        #endif
        isPaired = PairingFile.exists
        if let attempt { return attempt }
        let seesVPN = DeviceInfo.isVPNOn
        // A working connection proves the VPN is on, even if it can't be seen.
        if seesVPN || didSeeVPN || state != .ready { isVPNOn = seesVPN }
        didSeeVPN = seesVPN
        guard isPaired else {
            state = .notPaired
            return Task {}
        }
        let task = Task {
            await run()
            attempt = nil
        }
        attempt = task
        return task
    }

    /// For a new pairing file. A check that is already running still uses the old one.
    func checkAgain() {
        guard let attempt else {
            check()
            return
        }
        Task {
            await attempt.value
            check()
        }
    }

    /// iOS doesn't say when a VPN turns on or off, so this looks while the app is open.
    func watchVPN() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled, attempt == nil, DeviceInfo.isVPNOn != didSeeVPN { check() }
        }
    }

    /// Waits until the connection is ready, or throws what is wrong.
    func requireReady() async throws {
        if state != .ready { await check().value }
        switch state {
        case .ready: return
        case .failed(let message): throw Problem(message: message)
        default: throw Problem(message: "Pair this iPhone first. It’s in Settings.")
        }
    }

    struct Problem: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private func run() async {
        // Coming back to the app shouldn't make a working connection flicker.
        if state != .ready { state = .connecting }
        do {
            let isInstalled = try await onQueue { try DeveloperImage.isInstalled(over: Tunnel()) }
            if !isInstalled {
                state = .installing
                try await DeveloperImage.downloadIfNeeded()
                try await onQueue { try DeveloperImage.install(over: Tunnel()) }
            }
            state = .ready
            isVPNOn = true
        } catch {
            NSLog("[Pocketknife] Connection failed: %@", String(describing: error))
            state = .failed(error.localizedDescription)
            isVPNOn = DeviceInfo.isVPNOn
        }
    }

    private func onQueue<Value>(_ work: @escaping () throws -> Value) async throws -> Value {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { continuation.resume(with: Result(catching: work)) }
        }
    }
}
