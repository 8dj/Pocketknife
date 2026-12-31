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

    private init() {}

    /// Checks everything again. Safe to call often: a check that is running is reused.
    @discardableResult
    func check() -> Task<Void, Never> {
        isPaired = PairingFile.exists
        isVPNOn = DeviceInfo.isVPNOn
        if let attempt { return attempt }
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
        } catch {
            NSLog("[Pocketknife] Connection failed: %@", String(describing: error))
            state = .failed(error.localizedDescription)
        }
        isVPNOn = DeviceInfo.isVPNOn
    }

    private func onQueue<Value>(_ work: @escaping () throws -> Value) async throws -> Value {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { continuation.resume(with: Result(catching: work)) }
        }
    }
}
