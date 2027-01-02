import Foundation
import Network

/// Finds the port the iPhone's pairing service listens on. It is normally 49152, but
/// iOS can move it, so the service is looked up first. That can take seconds, so a port
/// that worked is used again until it doesn't work anymore.
/// Based on StikDebug's RemotePairingPortResolver (AGPL-3.0).
final class PortFinder {
    static let usual: UInt16 = 49152
    private static let lock = NSLock()
    private static var known: UInt16?

    /// Blocks while looking. Never call it on the main thread.
    static func port() -> UInt16 { lock.withLock { known } ?? find() }

    static func remember(_ port: UInt16) { lock.withLock { known = port } }

    static func forget(_ port: UInt16) { lock.withLock { if known == port { known = nil } } }

    private let queue = DispatchQueue(label: "pocketknife.port-finder")
    private let done = DispatchSemaphore(value: 0)
    private var browser: NWBrowser?
    private var connection: NWConnection?
    private var foundLoopback = false
    private var port: UInt16?
    private var isFinished = false

    /// Blocks for up to `timeout`. Never call it on the main thread.
    private static func find(timeout: TimeInterval = 4) -> UInt16 {
        let finder = PortFinder()
        finder.queue.async { finder.start() }
        _ = finder.done.wait(timeout: .now() + timeout)
        return finder.queue.sync {
            finder.finish()
            return finder.port ?? usual
        }
    }

    private func start() {
        let parameters = NWParameters.tcp
        parameters.includePeerToPeer = true
        let browser = NWBrowser(for: .bonjour(type: "_remotepairing._tcp", domain: "local."), using: parameters)
        self.browser = browser
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            self?.consider(results, parameters: parameters)
        }
        browser.stateUpdateHandler = { [weak self] state in
            if case .failed = state { self?.finish() }
        }
        browser.start(queue: queue)
    }

    private func consider(_ results: Set<NWBrowser.Result>, parameters: NWParameters) {
        guard !isFinished else { return }
        // Another iPhone on the same Wi-Fi can show up too. This one is on the loopback interface.
        let onLoopback = results.first { $0.interfaces.contains { $0.type == .loopback } }
        guard let choice = onLoopback ?? results.first,
              connection == nil || (!foundLoopback && onLoopback != nil) else { return }
        foundLoopback = onLoopback != nil
        connection?.cancel()

        let connection = NWConnection(to: choice.endpoint, using: parameters)
        self.connection = connection
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            guard let self, let connection, self.connection === connection, !self.isFinished else { return }
            switch state {
            case .ready, .waiting:
                if case .hostPort(_, let port)? = connection.currentPath?.remoteEndpoint, port.rawValue != 0 {
                    self.port = port.rawValue
                    self.finish()
                }
            case .failed:
                self.finish()
            default:
                break
            }
        }
        connection.start(queue: queue)
    }

    private func finish() {
        guard !isFinished else { return }
        isFinished = true
        browser?.cancel()
        connection?.cancel()
        done.signal()
    }
}
