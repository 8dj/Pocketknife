import Darwin
import Foundation
import idevice

/// One connection to the iPhone's own developer services, through LocalDevVPN.
/// Not thread safe: use each tunnel from a single queue.
final class Tunnel {
    static let address = "10.7.0.1"

    let adapter: OpaquePointer
    let handshake: OpaquePointer

    /// Blocks while connecting.
    init() throws {
        let pairing = try PairingFile.open()
        defer { rp_pairing_file_free(pairing) }

        var socketAddress = sockaddr_in()
        socketAddress.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        socketAddress.sin_family = sa_family_t(AF_INET)
        guard inet_pton(AF_INET, Self.address, &socketAddress.sin_addr) == 1 else {
            throw LinkError(.address, detail: Self.address)
        }
        let port = PortFinder.port()
        socketAddress.sin_port = port.bigEndian

        var adapter: OpaquePointer?
        var handshake: OpaquePointer?
        let error = withUnsafePointer(to: &socketAddress) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                tunnel_create_rppairing(
                    $0, socklen_t(MemoryLayout<sockaddr_in>.size),
                    "Pocketknife", pairing, nil, nil, &adapter, &handshake
                )
            }
        }
        if let error {
            PortFinder.forget(port)
            if let handshake { rsd_handshake_free(handshake) }
            if let adapter { adapter_free(adapter) }
            throw LinkError(.tunnel, consuming: error)
        }
        guard let adapter, let handshake else {
            if let handshake { rsd_handshake_free(handshake) }
            if let adapter { adapter_free(adapter) }
            throw LinkError(.tunnel, detail: "Incomplete tunnel")
        }
        self.adapter = adapter
        self.handshake = handshake
        PortFinder.remember(port)
    }

    /// Another pair of handles for the same connection, so that a second thread can use it.
    init(sharing other: Tunnel) {
        adapter = adapter_clone(other.adapter)
        handshake = rsd_handshake_clone(other.handshake)
    }

    deinit {
        rsd_handshake_free(handshake)
        adapter_free(adapter)
    }
}
