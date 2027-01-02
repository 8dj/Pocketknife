import Foundation

/// Callbacks can come more often than once, but somebody who waits for them may only get one answer.
final class Once<Value: Sendable, Failure: Error>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Value, Failure>?

    init(_ continuation: CheckedContinuation<Value, Failure>) { self.continuation = continuation }

    /// Every answer after the first one is ignored.
    func answer(_ result: Result<Value, Failure>) {
        let waiting = lock.withLock {
            defer { continuation = nil }
            return continuation
        }
        waiting?.resume(with: result)
    }
}
