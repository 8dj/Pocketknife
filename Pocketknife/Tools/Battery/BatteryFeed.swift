import Foundation
import idevice

enum BatteryFeed {
    static func readings(every seconds: TimeInterval = 3) -> AsyncThrowingStream<BatteryReading, Error> {
        #if targetEnvironment(simulator)
        return SimulatedPhone.feed(every: seconds, SimulatedPhone.battery)
        #else
        return LiveFeed.make { tunnel, output in
            try tunnel.with(
                .service("read the battery"), open: diagnostics_relay_client_connect_rsd, close: diagnostics_relay_client_free
            ) { client in
                repeat { output.send(try read(from: client)) } while output.wait(seconds)
            }
        }
        #endif
    }

    private static func read(from client: OpaquePointer) throws -> BatteryReading {
        for name in ["IOPMPowerSource", "AppleSmartBattery"] {
            guard var reading = try entry(name, from: client).flatMap(BatteryReading.init(registry:)) else { continue }
            // Since iOS 27.2 the temperature is only there.
            if reading.temperature == nil, let pack = try entry("AppleSmartBatteryPack", from: client) {
                reading.temperature = BatteryReading.temperature(in: pack)
            }
            return reading
        }
        throw LinkError(.service("read the battery"), detail: "No battery entry")
    }

    /// One of the entries in iOS's list of hardware.
    private static func entry(_ name: String, from client: OpaquePointer) throws -> [String: Any]? {
        var node: plist_t?
        try LinkError.check(.service("read the battery"), diagnostics_relay_client_ioregistry(client, nil, nil, name, &node))
        return Plist.take(node) as? [String: Any]
    }
}
