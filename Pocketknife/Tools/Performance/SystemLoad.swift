import Foundation

/// How busy the whole iPhone is. Every app may ask iOS this, so it works without the connection.
struct SystemLoad {
    /// Counts since the iPhone started. Two of them, a moment apart, give a percentage.
    struct Ticks: Equatable {
        var busy: UInt64
        var total: UInt64

        /// From 0 to 100, or nil when no time passed.
        func percent(since old: Ticks) -> Double? {
            guard total > old.total, busy >= old.busy else { return nil }
            return min(100, Double(busy - old.busy) / Double(total - old.total) * 100)
        }
    }

    static func ticks() -> Ticks? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let (user, system, idle, nice) = info.cpu_ticks
        let busy = UInt64(user) + UInt64(system) + UInt64(nice)
        return Ticks(busy: busy, total: busy + UInt64(idle))
    }

    /// What apps and iOS hold on to, in bytes. Memory that iOS can take back at once doesn't count.
    static func memoryUsed() -> UInt64? {
        var info = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let pages = UInt64(info.active_count) + UInt64(info.wire_count) + UInt64(info.compressor_page_count)
        return pages * UInt64(vm_kernel_page_size)
    }

    /// The size on the box. iOS keeps a little for itself, so the number it gives is slightly lower.
    static var memoryTotal: Int {
        Int((Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824).rounded(.up))
    }
}
