import Darwin
import Foundation
import idevice

/// Acts as the "computer" that iOS 27 pairs with, on this same iPhone.
/// Based on StikDebug's OnDevicePairingService (AGPL-3.0).
final class PairingHost: @unchecked Sendable {
    static let name = "Pocketknife"
    static let serviceType = "_remotepairing-pairable-host._tcp."

    struct Advertisement {
        let serviceName: String
        let port: UInt16
        let record: [String: Data]
    }

    enum Failure: LocalizedError {
        case setup(String)
        case otherDevice
        case cancelled
        case rejected(String)

        var errorDescription: String? {
            switch self {
            case .setup: return "Pairing couldn’t start. Check that you’re on Wi-Fi, then try again."
            case .otherDevice: return "Another device tried to pair. Try again from this iPhone’s Settings."
            case .cancelled: return "Pairing was cancelled."
            case .rejected: return "Pairing didn’t finish. Check the code and try again."
            }
        }
    }

    let advertisement: Advertisement

    private let host: OpaquePointer
    private let lock = NSLock()
    private var listener: Int32
    private var isCancelled = false

    init() throws {
        var host: OpaquePointer?
        var serviceName: UnsafeMutablePointer<CChar>?
        var record: UnsafeMutablePointer<UInt8>?
        var recordLength: UInt = 0
        // `false` asks for a random code instead of pairing without one.
        let error = pairable_host_prepare(Self.name, "Mac17,7", false, &host, &serviceName, &record, &recordLength, nil)
        if let error { throw Failure.setup(LinkError(.pairingFile, consuming: error).detail) }
        defer {
            if let serviceName { idevice_string_free(serviceName) }
            if let record { idevice_data_free(record, recordLength) }
        }
        guard let host else { throw Failure.setup("No host") }
        guard let serviceName, let record,
              let entries = Self.entries(in: Data(bytes: record, count: Int(recordLength))) else {
            pairable_host_free(host)
            throw Failure.setup("No Bonjour record")
        }
        do {
            let (listener, port) = try Self.listen()
            self.listener = listener
            self.host = host
            advertisement = Advertisement(serviceName: String(cString: serviceName), port: port, record: entries)
        } catch {
            pairable_host_free(host)
            throw error
        }
    }

    deinit {
        closeListener()
        pairable_host_free(host)
    }

    /// Unblocks `waitForPairing`.
    func cancel() {
        lock.withLock { isCancelled = true }
        closeListener()
    }

    /// Blocks until this iPhone pairs. Returns the finished pairing file.
    /// `onCode` runs when Settings connects, which is when the code first exists.
    func waitForPairing(onCode: @escaping (String) -> Void) throws -> Data {
        let socket = lock.withLock { listener }
        guard socket >= 0 else { throw Failure.cancelled }
        let connection = Darwin.accept(socket, nil, nil)
        guard connection >= 0 else {
            throw lock.withLock { isCancelled } ? Failure.cancelled : Failure.setup(String(cString: strerror(errno)))
        }
        defer { Darwin.close(connection) }
        guard Self.isThisDevice(connection) else { throw Failure.otherDevice }

        let receiver = CodeReceiver(onCode)
        var file: OpaquePointer?
        let error = withExtendedLifetime(receiver) {
            pairable_host_accept_fd(host, connection, { code, context in
                guard let code, let context else { return }
                Unmanaged<CodeReceiver>.fromOpaque(context).takeUnretainedValue().send(String(cString: code))
            }, Unmanaged.passUnretained(receiver).toOpaque(), nil, &file)
        }
        if let error { throw Failure.rejected(LinkError(.pairingFile, consuming: error).detail) }
        guard let file else { throw Failure.rejected("No pairing file") }
        defer { rp_pairing_file_free(file) }
        guard !lock.withLock({ isCancelled }) else { throw Failure.cancelled }

        var bytes: UnsafeMutablePointer<UInt8>?
        var length: UInt = 0
        if let error = rp_pairing_file_to_bytes(file, &bytes, &length) {
            throw Failure.rejected(LinkError(.pairingFile, consuming: error).detail)
        }
        guard let bytes else { throw Failure.rejected("Empty pairing file") }
        defer { idevice_data_free(bytes, length) }
        return Data(bytes: bytes, count: Int(length))
    }

    private final class CodeReceiver {
        let send: (String) -> Void
        init(_ send: @escaping (String) -> Void) { self.send = send }
    }

    private func closeListener() {
        lock.withLock {
            guard listener >= 0 else { return }
            Darwin.shutdown(listener, SHUT_RDWR)
            Darwin.close(listener)
            listener = -1
        }
    }

    // MARK: - Sockets

    private static func listen() throws -> (socket: Int32, port: UInt16) {
        let listener = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard listener >= 0 else { throw Failure.setup("No socket") }

        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr = in_addr(s_addr: INADDR_ANY)
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)

        let isListening = withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { address in
                Darwin.bind(listener, address, length) == 0
                    && Darwin.listen(listener, 1) == 0
                    && Darwin.getsockname(listener, address, &length) == 0
            }
        }
        guard isListening else {
            Darwin.close(listener)
            throw Failure.setup("Couldn’t listen")
        }
        return (listener, UInt16(bigEndian: address.sin_port))
    }

    /// An iPhone pairing with itself has the same address on both ends.
    private static func isThisDevice(_ connection: Int32) -> Bool {
        func address(_ read: (Int32, UnsafeMutablePointer<sockaddr>, UnsafeMutablePointer<socklen_t>) -> Int32) -> in_addr_t? {
            var address = sockaddr_in()
            var length = socklen_t(MemoryLayout<sockaddr_in>.size)
            let result = withUnsafeMutablePointer(to: &address) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { read(connection, $0, &length) }
            }
            return result == 0 ? address.sin_addr.s_addr : nil
        }
        guard let peer = address({ Darwin.getpeername($0, $1, $2) }),
              let local = address({ Darwin.getsockname($0, $1, $2) }) else { return false }
        return peer == local
    }

    private static func entries(in data: Data) -> [String: Data]? {
        guard let list = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return nil }
        return list.compactMapValues { value in
            switch value {
            case let text as String: return Data(text.utf8)
            case let data as Data: return data
            case let number as NSNumber: return Data(number.stringValue.utf8)
            default: return nil
            }
        }
    }
}
