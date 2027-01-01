import Foundation
import idevice

/// What the iPhone tells a computer about itself, and most apps never get to see.
struct DeviceFacts: Equatable {
    var modelNumber: String?
    var hardware: String?
    var build: String?
    var serial: String?
    var bootloader: String?
    var modem: String?
    var wifiAddress: String?
    var bluetoothAddress: String?
    var isActivated: Bool?

    init() {}

    init(values: [String: Any]) {
        func text(_ key: String) -> String? { (values[key] as? String).flatMap { $0.isEmpty ? nil : $0 } }
        // "MYW33" and "LL/A" belong together: the last part is the region it was sold in.
        modelNumber = text("ModelNumber").map { $0 + (text("RegionInfo") ?? "") }
        hardware = text("HardwareModel")
        build = text("BuildVersion")
        serial = text("SerialNumber")
        bootloader = text("FirmwareVersion")
        modem = text("BasebandVersion")
        wifiAddress = text("WiFiAddress")?.uppercased()
        bluetoothAddress = text("BluetoothAddress")?.uppercased()
        isActivated = text("ActivationState").map { $0 == "Activated" }
    }

    static func read(over tunnel: Tunnel) throws -> DeviceFacts {
        let step = LinkError.Step.service("read its details")
        return try tunnel.with(step, open: lockdownd_connect_rsd, close: lockdownd_client_free) { client in
            var node: plist_t?
            try LinkError.check(step, lockdownd_get_value(client, nil, nil, &node))
            guard let values = Plist.take(node) as? [String: Any] else { throw LinkError(step, detail: "No values") }
            return DeviceFacts(values: values)
        }
    }

    static func current() async throws -> DeviceFacts {
        #if targetEnvironment(simulator)
        return SimulatedPhone.facts
        #else
        return try await Tunnel.run(read)
        #endif
    }

    // MARK: - What needs no connection

    /// When the iPhone was last started.
    static var started: Date? {
        var time = timeval()
        var size = MemoryLayout<timeval>.stride
        guard sysctlbyname("kern.boottime", &time, &size, nil, 0) == 0, time.tv_sec > 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(time.tv_sec))
    }

    static func chip(for identifier: String) -> String? {
        let parts = identifier.drop { !$0.isNumber }.split(separator: ",").compactMap { Int($0) }
        guard identifier.hasPrefix("iPhone"), parts.count == 2 else { return nil }
        switch (parts[0], parts[1]) {
        case (11, _): return "A12 Bionic"
        case (12, _): return "A13 Bionic"
        case (13, _): return "A14 Bionic"
        case (14, _): return "A15 Bionic"
        case (15, _): return "A16 Bionic"
        case (16, _): return "A17 Pro"
        case (17, 1), (17, 2): return "A18 Pro"
        case (17, _): return "A18"
        case (18, 1), (18, 2), (18, 4): return "A19 Pro"
        case (18, _): return "A19"
        default: return nil
        }
    }
}
