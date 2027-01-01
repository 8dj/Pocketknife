import Foundation
import idevice

extension Tunnel {
    typealias Failure = UnsafeMutablePointer<IdeviceFfiError>

    /// Runs one job over a tunnel of its own, away from the main thread.
    static func run<Value>(_ job: @escaping (Tunnel) throws -> Value) async throws -> Value {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result { try job(Tunnel()) })
            }
        }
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
