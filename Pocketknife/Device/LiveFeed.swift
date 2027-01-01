import Foundation

/// Values that keep coming from the iPhone for as long as someone listens.
///
/// The library waits for the next value without a time limit, so every feed has its own thread and its
/// own tunnel. When the listener goes away the tunnel is closed, which wakes that thread up to end.
enum LiveFeed {
    /// How long a feed waits for its first value before it says that the iPhone doesn't answer.
    static var patience: TimeInterval = 20

    /// `read` runs on the feed's thread and sends values until `output.isOpen` turns false or it throws.
    /// Only the newest values are kept when the listener is slower than the iPhone.
    static func make<Value>(
        keepingNewest count: Int = 1,
        _ read: @escaping (Tunnel, Output<Value>) throws -> Void
    ) -> AsyncThrowingStream<Value, Error> {
        AsyncThrowingStream(bufferingPolicy: .bufferingNewest(count)) { continuation in
            let output = Output(continuation)
            continuation.onTermination = { _ in output.close() }
            let thread = Thread {
                do {
                    let tunnel = try Tunnel()
                    guard output.open(tunnel) else { return continuation.finish() }
                    DispatchQueue.global().asyncAfter(deadline: .now() + patience) { [weak output] in output?.giveUpIfSilent() }
                    try read(tunnel, output)
                    continuation.finish()
                } catch {
                    output.finish(after: error)
                }
            }
            thread.name = "Pocketknife live feed"
            thread.qualityOfService = .userInitiated
            thread.start()
        }
    }

    final class Output<Value>: @unchecked Sendable {
        private enum State { case starting, open, closed, silent }

        private let continuation: AsyncThrowingStream<Value, Error>.Continuation
        private let condition = NSCondition()
        private var state = State.starting
        private var tunnel: Tunnel?
        private var hasSent = false

        fileprivate init(_ continuation: AsyncThrowingStream<Value, Error>.Continuation) {
            self.continuation = continuation
        }

        var isOpen: Bool { condition.withLock { state == .open } }

        func send(_ value: Value) {
            condition.withLock { hasSent = true }
            continuation.yield(value)
        }

        /// Pauses between two values. Returns false when the feed ended in the meantime.
        func wait(_ seconds: TimeInterval) -> Bool {
            let end = Date(timeIntervalSinceNow: seconds)
            return condition.withLock {
                while state == .open, condition.wait(until: end) {}
                return state == .open
            }
        }

        fileprivate func open(_ tunnel: Tunnel) -> Bool {
            condition.withLock {
                guard state == .starting else { return false }
                state = .open
                self.tunnel = tunnel
                return true
            }
        }

        fileprivate func close() { end(as: .closed) }

        fileprivate func giveUpIfSilent() {
            if condition.withLock({ !hasSent }) { end(as: .silent) }
        }

        private func end(as newState: State) {
            let tunnel: Tunnel? = condition.withLock {
                guard state == .starting || state == .open else { return nil }
                state = newState
                condition.broadcast()
                defer { self.tunnel = nil }
                return self.tunnel
            }
            tunnel?.close()
        }

        fileprivate func finish(after error: Error) {
            switch condition.withLock({ state }) {
            case .closed: continuation.finish()
            case .silent: continuation.finish(throwing: LinkError(.silence, detail: "No first value"))
            case .starting, .open: continuation.finish(throwing: error)
            }
        }
    }
}
