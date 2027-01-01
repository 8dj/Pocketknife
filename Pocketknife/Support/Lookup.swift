import Foundation

/// Turns names of websites into addresses and back. Both block, so they run on threads of their own.
enum Lookup {
    /// Nil when the name isn't known or there is no connection.
    static func addresses(of host: String) async -> [String]? {
        await onQueue {
            var hints = addrinfo()
            hints.ai_socktype = SOCK_STREAM
            var list: UnsafeMutablePointer<addrinfo>?
            guard getaddrinfo(host, nil, &hints, &list) == 0, let first = list else { return nil }
            defer { freeaddrinfo(list) }
            return sequence(first: first, next: { $0.pointee.ai_next }).compactMap { entry in
                entry.pointee.ai_addr.flatMap { text(of: $0, length: entry.pointee.ai_addrlen, flags: NI_NUMERICHOST) }
            }
        }
    }

    /// The name that belongs to an address.
    static func name(of address: String) async -> String? {
        await onQueue {
            var hints = addrinfo()
            hints.ai_flags = AI_NUMERICHOST
            hints.ai_socktype = SOCK_STREAM
            var list: UnsafeMutablePointer<addrinfo>?
            guard getaddrinfo(address, nil, &hints, &list) == 0, let entry = list, let target = entry.pointee.ai_addr else { return nil }
            defer { freeaddrinfo(list) }
            return text(of: target, length: entry.pointee.ai_addrlen, flags: NI_NAMEREQD)
        }
    }

    /// A few at a time.
    private static let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 8
        queue.qualityOfService = .userInitiated
        return queue
    }()

    private static func onQueue<Value>(_ work: @escaping () -> Value) async -> Value {
        await withCheckedContinuation { continuation in queue.addOperation { continuation.resume(returning: work()) } }
    }

    private static func text(of address: UnsafeMutablePointer<sockaddr>, length: socklen_t, flags: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        guard getnameinfo(address, length, &buffer, socklen_t(buffer.count), nil, 0, flags) == 0 else { return nil }
        return String(cString: buffer)
    }
}
