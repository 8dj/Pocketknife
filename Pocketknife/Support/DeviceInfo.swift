import Darwin
import UIKit

enum DeviceInfo {
    /// Apple's internal code, such as "iPhone17,2".
    static let identifier: String = {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] { return simulated }
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
    }()

    static var name: String { DeviceModelName.name(for: identifier) }

    /// "17,2" for an iPhone17,2. Nil when the name already is the raw code.
    static var code: String? {
        guard name != identifier else { return nil }
        return String(identifier.drop { !$0.isNumber })
    }

    static var system: String { "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)" }

    /// iOS 27 added pairing from the Developer Mode page, with no computer.
    static var canPairItself: Bool {
        #if targetEnvironment(simulator)
        if UserDefaults.standard.bool(forKey: "simulatedPairing") { return true }
        #endif
        if #available(iOS 27.0, *) { return true }
        return false
    }

    /// Nil when iOS does not let the app read it.
    static var developerMode: Bool? {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("security.mac.amfi.developer_mode_status", &value, &size, nil, 0) == 0 else { return nil }
        return value != 0
    }

    /// True while LocalDevVPN is on. It stands in for this iPhone at `Tunnel.address`, but the address
    /// it gives itself differs between versions and can be changed, so the way there counts too.
    static var isVPNOn: Bool {
        let tunnels = ipv4Interfaces().filter { $0.name.hasPrefix("utun") }
        if tunnels.contains(where: { $0.address >> 16 == 0x0A07 }) { return true } // 10.7.x.x
        guard let way = interface(towards: Tunnel.address), way.hasPrefix("utun") else { return false }
        // A VPN that carries everything, like one for privacy, is a different app.
        return way != interface(towards: "192.0.2.1")
    }

    private static func ipv4Interfaces() -> [(name: String, address: UInt32)] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return [] }
        defer { freeifaddrs(list) }
        return sequence(first: first, next: { $0.pointee.ifa_next }).compactMap { entry in
            guard let address = entry.pointee.ifa_addr,
                  address.pointee.sa_family == sa_family_t(AF_INET) else { return nil }
            let ip = address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                UInt32(bigEndian: $0.pointee.sin_addr.s_addr)
            }
            return (String(cString: entry.pointee.ifa_name), ip)
        }
    }

    /// The interface iOS would use to reach an address. Nothing is sent: connecting a UDP socket
    /// only picks the way out.
    private static func interface(towards address: String) -> String? {
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        var target = sockaddr_in()
        target.sin_len = UInt8(length)
        target.sin_family = sa_family_t(AF_INET)
        target.sin_port = UInt16(9).bigEndian
        guard inet_pton(AF_INET, address, &target.sin_addr) == 1 else { return nil }
        let descriptor = socket(AF_INET, SOCK_DGRAM, 0)
        guard descriptor >= 0 else { return nil }
        defer { close(descriptor) }

        let didConnect = withUnsafePointer(to: &target) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(descriptor, $0, length) }
        }
        guard didConnect == 0 else { return nil }
        var local = sockaddr_in()
        let didRead = withUnsafeMutablePointer(to: &local) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(descriptor, $0, &length) }
        }
        guard didRead == 0 else { return nil }
        let ip = UInt32(bigEndian: local.sin_addr.s_addr)
        return ipv4Interfaces().first { $0.address == ip }?.name
    }
}
