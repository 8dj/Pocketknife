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

    /// True when a VPN tunnel with LocalDevVPN's address range is up.
    static var isVPNOn: Bool {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return false }
        defer { freeifaddrs(list) }
        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            guard let address = pointer.pointee.ifa_addr,
                  address.pointee.sa_family == sa_family_t(AF_INET),
                  String(cString: pointer.pointee.ifa_name).hasPrefix("utun") else { continue }
            let ip = address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                UInt32(bigEndian: $0.pointee.sin_addr.s_addr)
            }
            if ip >> 8 == 0x0A0700 { return true } // 10.7.0.x
        }
        return false
    }
}
