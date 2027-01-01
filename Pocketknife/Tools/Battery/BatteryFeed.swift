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
            var node: plist_t?
            try LinkError.check(.service("read the battery"), diagnostics_relay_client_ioregistry(client, nil, nil, name, &node))
            if let registry = Plist.take(node) as? [String: Any], let reading = BatteryReading(registry: registry) { return reading }
        }
        throw LinkError(.service("read the battery"), detail: "No battery entry")
    }
}
