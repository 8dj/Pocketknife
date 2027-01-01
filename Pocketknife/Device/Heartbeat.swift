import Foundation
import idevice

/// iOS asks long connections now and then whether they are still there. This answers until it is stopped.
final class Heartbeat: @unchecked Sendable {
    private let lock = NSLock()
    private var tunnel: Tunnel?
    private var isOver = false

    func start() {
        let thread = Thread { [self] in beat() }
        thread.name = "Pocketknife heartbeat"
        thread.start()
    }

    func stop() {
        let tunnel: Tunnel? = lock.withLock {
            isOver = true
            defer { self.tunnel = nil }
            return self.tunnel
        }
        tunnel?.close()
    }

    /// It is a help and not a must, so problems only end it.
    private func beat() {
        guard let tunnel = try? Tunnel(), lock.withLock({ if !isOver { self.tunnel = tunnel }; return !isOver }) else { return }
        try? tunnel.with(.service("stay connected"), open: heartbeat_connect_rsd, close: heartbeat_client_free) { client in
            while !lock.withLock({ isOver }) {
                var next: UInt64 = 0
                if let error = heartbeat_get_marco(client, 15, &next) {
                    let detail = error.pointee.message.map { String(cString: $0) } ?? ""
                    idevice_error_free(error)
                    // No question for a while is fine.
                    guard detail.contains("Timeout") else { return }
                    continue
                }
                if let error = heartbeat_send_polo(client) { return idevice_error_free(error) }
            }
        }
    }
}
