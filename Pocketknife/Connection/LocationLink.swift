import CoreLocation
import Foundation
import idevice

/// Sends fake locations to iOS. The connection is kept open and rebuilt when it breaks.
/// Based on RouteSim's location bridge.
final class LocationLink: @unchecked Sendable {
    static let shared = LocationLink()

    // Every library call and the properties below stay on this queue.
    private let queue = DispatchQueue(label: "pocketknife.location-link", qos: .userInitiated)
    private var tunnel: Tunnel?
    private var server: OpaquePointer?
    private var session: OpaquePointer?

    private init() {}

    func set(_ coordinate: CLLocationCoordinate2D) async throws {
        try await run { try self.setNow(coordinate) }
    }

    /// Gives the real GPS back.
    func clear() async throws {
        try await run {
            // The old connection may have died, so a new one is made just to turn it off.
            let session = try self.session ?? self.connect()
            defer { self.disconnect() }
            if let error = location_simulation_clear(session) {
                throw LinkError(.location, consuming: error)
            }
        }
    }

    private func setNow(_ coordinate: CLLocationCoordinate2D) throws {
        if let session {
            guard let error = location_simulation_set(session, coordinate.latitude, coordinate.longitude) else { return }
            idevice_error_free(error)
            disconnect()
        }
        let session = try connect()
        if let error = location_simulation_set(session, coordinate.latitude, coordinate.longitude) {
            disconnect()
            throw LinkError(.location, consuming: error)
        }
    }

    private func connect() throws -> OpaquePointer {
        let tunnel = try Tunnel.connect()
        // Swift may otherwise let go of it while the library is still using it.
        defer { withExtendedLifetime(tunnel) {} }
        var server: OpaquePointer?
        if let error = remote_server_connect_rsd(tunnel.adapter, tunnel.handshake, &server) {
            throw LinkError(.developerServices, consuming: error)
        }
        guard let server else { throw LinkError(.developerServices, detail: "No server") }

        var session: OpaquePointer?
        if let error = location_simulation_new(server, &session) {
            remote_server_free(server)
            throw LinkError(.developerServices, consuming: error)
        }
        guard let session else {
            remote_server_free(server)
            throw LinkError(.developerServices, detail: "No session")
        }
        // The session borrows the server, and the server borrows the tunnel, so all three are kept.
        self.tunnel = tunnel
        self.server = server
        self.session = session
        return session
    }

    private func disconnect() {
        if let session { location_simulation_free(session) }
        session = nil
        if let server { remote_server_free(server) }
        server = nil
        tunnel = nil
    }

    private func run(_ work: @escaping () throws -> Void) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                continuation.resume(with: Result(catching: work))
            }
        }
    }
}
