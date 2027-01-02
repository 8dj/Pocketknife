import Foundation
import idevice

extension Tunnel {
    typealias Failure = UnsafeMutablePointer<IdeviceFfiError>

    /// How long to wait before each new attempt. Shorter in tests.
    static var pauses: [TimeInterval] = [0.6, 1.5]

    /// Connects, and tries again when iOS turned it away. That happens now and then, mostly right after another
    /// connection, and a moment later it works.
    static func connect() throws -> Tunnel {
        for pause in pauses {
            let start = ProcessInfo.processInfo.systemUptime
            do { return try Tunnel() } catch let error as LinkError {
                // What took long ran into a time limit, and would do that again.
                guard error.mayBeTheConnection, DeviceInfo.isVPNOn, ProcessInfo.processInfo.systemUptime - start < 4 else { throw error }
                Thread.sleep(forTimeInterval: pause)
            }
        }
        return try Tunnel()
    }

    /// Runs one job over the shared connection, away from the main thread.
    static func run<Value>(_ job: @escaping (Tunnel) throws -> Value) async throws -> Value {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result { try SharedTunnel.shared.use(job) })
            }
        }
    }

    /// Whether anything still answers over it. Asks a service that every iPhone has.
    var isAlive: Bool {
        (try? with(.service("answer"), open: lockdownd_connect_rsd, close: lockdownd_client_free) { _ in }) != nil
    }

    /// Opens one of the iPhone's services for the length of `body`.
    func with<Value>(
        _ step: LinkError.Step,
        open: (OpaquePointer, OpaquePointer, UnsafeMutablePointer<OpaquePointer?>) -> Failure?,
        close: (OpaquePointer) -> Void,
        _ body: (OpaquePointer) throws -> Value
    ) throws -> Value {
        var service: OpaquePointer?
        if let error = open(adapter, handshake, &service) { throw LinkError(step, consuming: error) }
        guard let service else { throw LinkError(step, detail: "No service") }
        defer { close(service) }
        return try body(service)
    }

    /// Opens one of Apple's developer instruments for the length of `body`. Each needs a server of its own.
    func withInstrument<Value>(
        _ step: LinkError.Step,
        open: (OpaquePointer, UnsafeMutablePointer<OpaquePointer?>) -> Failure?,
        close: (OpaquePointer) -> Void,
        _ body: (OpaquePointer) throws -> Value
    ) throws -> Value {
        try with(step, open: remote_server_connect_rsd, close: remote_server_free) { server in
            var instrument: OpaquePointer?
            if let error = open(server, &instrument) { throw LinkError(step, consuming: error) }
            guard let instrument else { throw LinkError(step, detail: "No instrument") }
            defer { close(instrument) }
            return try body(instrument)
        }
    }

    /// Ends every conversation over this tunnel, from any thread. What is waiting for an answer gets an error.
    func close() {
        if let error = adapter_close(adapter) { idevice_error_free(error) }
    }
}

extension LinkError {
    /// Throws when a library call didn't work.
    static func check(_ step: Step, _ error: Tunnel.Failure?) throws {
        if let error { throw LinkError(step, consuming: error) }
    }
}
