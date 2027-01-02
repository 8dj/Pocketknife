import Foundation
import idevice

/// The one connection that all tools share. Setting one up takes a moment, and iOS turns some away when several
/// arrive together, so it stays open for a while after its last use. A fake location has its own, because that
/// one may not end with a tool.
final class SharedTunnel {
    static let shared = SharedTunnel()
    /// How long it stays open when nobody uses it.
    static var patience: TimeInterval = 30

    /// Somebody's part of the connection.
    final class Loan {
        let tunnel: Tunnel
        /// Made for this loan, so it can't be a leftover that died in the meantime.
        let isNew: Bool
        fileprivate let number: Int
        private let lender: SharedTunnel
        private var isOver = false

        fileprivate init(tunnel: Tunnel, isNew: Bool, number: Int, lender: SharedTunnel) {
            (self.tunnel, self.isNew, self.number, self.lender) = (tunnel, isNew, number, lender)
        }

        /// From here on the connection may close. Safe to call more than once and from any thread.
        func end() {
            let isFirst = lender.condition.withLock {
                defer { isOver = true }
                return !isOver
            }
            if isFirst { lender.takeBack() }
        }

        deinit { end() }
    }

    private let condition = NSCondition()
    private var tunnel: Tunnel?
    /// Counts the connections, to tell an old one from its successor.
    private var number = 0
    private var isConnecting = false
    private var attempts = 0
    private var finished = 0
    /// Why the last finished attempt didn't work.
    private var failure: Error?
    private var users = 0
    private var visits = 0
    private var closesAtOnce = false

    /// Blocks while connecting. When several ask at the same time, one connects and the others wait for it.
    func borrow() throws -> Loan {
        condition.lock()
        defer { condition.unlock() }
        while tunnel == nil, isConnecting {
            let attempt = attempts
            while finished < attempt { condition.wait() }
            if tunnel == nil, let failure { throw failure }
        }
        var isNew = false
        if tunnel == nil {
            isConnecting = true
            attempts += 1
            condition.unlock()
            let result = Result { try Tunnel.connect() }
            condition.lock()
            isConnecting = false
            finished = attempts
            condition.broadcast()
            switch result {
            case .success(let new):
                (tunnel, failure, isNew) = (new, nil, true)
                number += 1
            case .failure(let error):
                failure = error
                throw error
            }
        }
        users += 1
        visits += 1
        return Loan(tunnel: Tunnel(sharing: tunnel!), isNew: isNew, number: number, lender: self)
    }

    /// Runs one job over it. A connection from before can have died without a word, for example while iOS had the
    /// app asleep, so then the job gets a second chance over a new one.
    func use<Value>(_ job: (Tunnel) throws -> Value) throws -> Value {
        let loan = try borrow()
        defer { loan.end() }
        do { return try job(loan.tunnel) } catch {
            guard isDead(loan, after: error), !loan.isNew else { throw error }
        }
        let second = try borrow()
        defer { second.end() }
        return try job(second.tunnel)
    }

    /// Whether the connection itself is gone, and not just the service that was asked. If so, the next one to ask
    /// gets a new one. Blocks while finding out.
    func isDead(_ loan: Loan, after error: Error) -> Bool {
        guard (error as? LinkError)?.mayBeTheConnection == true else { return false }
        let copy = condition.withLock { loan.number == number ? tunnel.map { Tunnel(sharing: $0) } : nil }
        // Without one, somebody else found out before.
        if let copy {
            if copy.isAlive { return false }
            drop(only: loan.number)
        }
        return true
    }

    /// Closes it now, for everyone. The next one to ask gets a new one.
    func drop() { drop(only: nil) }

    /// In the background iOS can put the app to sleep at any time, and connections don't survive that.
    func setInBackground(_ isInBackground: Bool) {
        let old: Tunnel? = condition.withLock {
            closesAtOnce = isInBackground
            return isInBackground && users == 0 ? takeOut() : nil
        }
        old?.close()
    }

    private func drop(only number: Int?) {
        let old = condition.withLock { number == nil || number == self.number ? takeOut() : nil }
        old?.close()
    }

    private func takeOut() -> Tunnel? {
        defer { tunnel = nil }
        return tunnel
    }

    fileprivate func takeBack() {
        let (old, visit): (Tunnel?, Int) = condition.withLock {
            users -= 1
            return (users == 0 && closesAtOnce ? takeOut() : nil, visits)
        }
        old?.close()
        DispatchQueue.global().asyncAfter(deadline: .now() + Self.patience) { [self] in
            let old = condition.withLock { users == 0 && visits == visit ? takeOut() : nil }
            old?.close()
        }
    }
}
