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
        return try await Tunnel.run(processNames)
        #endif
    }

    /// The names of everything that is running, by process number.
    static func processNames(over tunnel: Tunnel) throws -> [Int: String] {
        try tunnel.withInstrument(step, open: device_info_new, close: device_info_free) { info in
            var list: UnsafeMutablePointer<UnsafeMutablePointer<IdeviceRunningProcess>?>?
            var count: UInt = 0
            try LinkError.check(step, device_info_running_processes(info, &list, &count))
            guard let list else { return [:] }
            defer { device_info_running_processes_free(list, count) }
            var names: [Int: String] = [:]
            for index in 0..<Int(count) {
                guard let process = list[index]?.pointee, let name = process.name else { continue }
                names[Int(process.pid)] = String(cString: name)
            }
            return names
        }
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
