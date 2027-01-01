import Foundation
import idevice

enum IconFeed {
    /// The icons of these apps as pictures, one after another in the same order. Apps without one are skipped.
    static func icons(of apps: [String]) -> AsyncThrowingStream<(app: String, picture: Data), Error> {
        #if targetEnvironment(simulator)
        return SimulatedPhone.icons(of: apps)
        #else
        let step = LinkError.Step.service("read app icons")
        return LiveFeed.make(keepingNewest: apps.count + 1) { tunnel, output in
            try tunnel.with(step, open: springboard_services_connect_rsd, close: springboard_services_free) { client in
                for app in apps where output.isOpen {
                    var bytes: UnsafeMutableRawPointer?
                    var count = 0
                    if let error = springboard_services_get_icon(client, app, &bytes, &count) {
                        idevice_error_free(error)
                        continue
                    }
                    guard let bytes else { continue }
                    output.send((app, Data(bytes: bytes, count: count)))
                    idevice_data_free(bytes.assumingMemoryBound(to: UInt8.self), UInt(count))
                }
            }
        }
        #endif
    }
}
