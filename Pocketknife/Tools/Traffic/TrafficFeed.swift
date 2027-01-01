import Foundation
import idevice

enum TrafficFeed {
    private static let step = LinkError.Step.service("watch the network")

    static func events() -> AsyncThrowingStream<[TrafficEvent], Error> {
        #if targetEnvironment(simulator)
        return SimulatedPhone.feed(every: 0.2, SimulatedPhone.traffic)
        #else
        // Every event matters for the totals, so none are dropped.
        return LiveFeed.make(keepingNewest: 100_000) { tunnel, output in
            try tunnel.withInstrument(step, open: network_monitor_new, close: network_monitor_free) { monitor in
                try LinkError.check(step, network_monitor_start(monitor))
                while output.isOpen {
                    var event: UnsafeMutablePointer<IdeviceNetworkEvent>?
                    try LinkError.check(step, network_monitor_next_event(monitor, &event))
                    guard let event else { continue }
                    defer { network_monitor_event_free(event) }
                    if let event = TrafficEvent(event.pointee) { output.send([event]) }
                }
            }
        }
        #endif
    }

    static func runningProcesses() async throws -> [Int: String] {
        #if targetEnvironment(simulator)
        return SimulatedPhone.processes
        #else
        return try await Tunnel.run(AppControl.running)
        #endif
    }
}

private extension TrafficEvent {
    init?(_ event: IdeviceNetworkEvent) {
        switch event.event_type {
        case ConnectionDetection:
            guard let address = event.remote_addr.addr else { return nil }
            self = .opened(
                connection: event.serial_number, process: Int(event.pid),
                address: String(cString: address), port: Int(event.remote_addr.port)
            )
        case ConnectionUpdate:
            self = .moved(connection: event.connection_serial, received: event.rx_bytes, sent: event.tx_bytes)
        default:
            return nil
        }
    }
}
