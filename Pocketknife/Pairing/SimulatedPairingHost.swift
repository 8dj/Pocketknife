#if targetEnvironment(simulator)
import Foundation

/// The pairing library only exists for real iPhones. The Simulator goes through the same steps
/// with a made-up code, so everything around pairing can still be tested.
final class SimulatedPairingHost: @unchecked Sendable {
    static let code = "482915"

    let advertisement = PairingHost.Advertisement(serviceName: PairingHost.name, port: 49_153, record: [:])
    private let isCancelled = DispatchSemaphore(value: 0)

    func cancel() { isCancelled.signal() }

    /// Leaves enough time to switch to Settings first, like a person would.
    func waitForPairing(onCode: @escaping (String) -> Void) throws -> Data {
        if isCancelled.wait(timeout: .now() + 8) == .timedOut {
            onCode(Self.code)
            isCancelled.wait()
        }
        throw PairingHost.Failure.cancelled
    }
}
#endif
