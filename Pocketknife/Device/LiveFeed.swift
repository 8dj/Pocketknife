import Foundation

/// Values that keep coming from the iPhone for as long as someone listens.
///
/// The library waits for the next value without a time limit, so every feed has a thread of its own. When the
/// listener goes away, that thread ends with the next value, or at the latest when the shared connection closes.
enum LiveFeed {
    /// How long a feed may stay silent before it says that the iPhone doesn't answer.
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
                    while let loan = try output.borrow() {
                        do { try read(loan.tunnel, output) } catch {
                            // A connection from before can have died in the meantime. A new one gets a chance.
                            let isDead = SharedTunnel.shared.isDead(loan, after: error)
                            guard isDead, !loan.isNew, !output.hasSent else { throw error }
                            continue
                        }
                        break
                    }
                    output.end()
                } catch { output.end(error) }
            }
            thread.name = "Pocketknife live feed"
            thread.qualityOfService = .userInitiated
            thread.start()
        }
    }

    final class Output<Value>: @unchecked Sendable {
        private let continuation: AsyncThrowingStream<Value, Error>.Continuation
        private let condition = NSCondition()
        private var isOver = false
        private var loan: SharedTunnel.Loan?
        private var count = 0

        fileprivate init(_ continuation: AsyncThrowingStream<Value, Error>.Continuation) {
            self.continuation = continuation
        }

        var isOpen: Bool { condition.withLock { !isOver } }
        fileprivate var hasSent: Bool { condition.withLock { count > 0 } }

        func send(_ value: Value) {
            condition.withLock { count += 1 }
            continuation.yield(value)
        }

        /// Pauses between two values. Returns false when the feed ended in the meantime.
        func wait(_ seconds: TimeInterval) -> Bool {
            let end = Date(timeIntervalSinceNow: seconds)
            return condition.withLock {
                while !isOver, condition.wait(until: end) {}
                return !isOver
            }
        }

        /// Nil when nobody listens anymore.
        fileprivate func borrow() throws -> SharedTunnel.Loan? {
            guard isOpen else { return nil }
            let new = try SharedTunnel.shared.borrow()
            let isWanted = condition.withLock {
                if !isOver { loan = new }
                return !isOver
            }
            guard isWanted else { return nil }
            watchForSilence(since: condition.withLock { count })
            return new
        }

        /// Looks again and again whether anything came. The thread may be stuck, so this doesn't wait for it.
        private func watchForSilence(since count: Int) {
            DispatchQueue.global().asyncAfter(deadline: .now() + patience) { [weak self] in
                guard let self, isOpen else { return }
                let (now, loan) = condition.withLock { (self.count, self.loan) }
                guard now == count else { return watchForSilence(since: now) }
                let error = LinkError(.silence, detail: now == 0 ? "No first value" : "Nothing after \(now) values")
                end(error)
                // If nothing answers anymore, the next attempt has to start with a new connection.
                if let loan { _ = SharedTunnel.shared.isDead(loan, after: error) }
            }
        }

        fileprivate func close() { end() }

        fileprivate func end(_ error: Error? = nil) {
            let loan: SharedTunnel.Loan? = condition.withLock {
                isOver = true
                condition.broadcast()
                defer { self.loan = nil }
                return self.loan
            }
            loan?.end()
            // Only the first of these counts, so an error after the listener left does nothing.
            continuation.finish(throwing: error)
        }
    }
}
