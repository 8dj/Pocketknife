import Foundation
import idevice

/// What one process is using right now.
struct ProcessLoad: Identifiable, Equatable {
    let id: Int
    let name: String
    /// Of one processor core, so it can pass 100.
    let processor: Double
    let memory: Int
}

enum PerformanceFeed {
    private static let step = LinkError.Step.service("measure performance")

    /// Every running process, busiest first.
    static func processes(every seconds: Double = 1) -> AsyncThrowingStream<[ProcessLoad], Error> {
        #if targetEnvironment(simulator)
        return SimulatedPhone.feed(every: seconds, SimulatedPhone.processes)
        #else
        return LiveFeed.make { tunnel, output in
            let offer = try offer(over: tunnel)
            let columns = offer.process.filter(Column.allCases.map(\.rawValue).contains)
            guard columns.contains(Column.pid.rawValue), columns.contains(Column.name.rawValue) else {
                throw LinkError(step, detail: "It only offers \(offer.process)")
            }
            try tunnel.withInstrument(step, open: sysmontap_new, close: sysmontap_free) { tap in
                try withCStrings(columns) { columnNames in
                    // The totals aren't used, but every program that gets answers asks for some.
                    try withCStrings(Array(offer.system.prefix(4))) { systemNames in
                        var config = IdeviceSysmontapConfig(
                            interval_ms: UInt32(seconds * 1_000),
                            process_attributes: columnNames, process_attributes_count: UInt(columns.count),
                            system_attributes: systemNames, system_attributes_count: UInt(min(4, offer.system.count))
                        )
                        try LinkError.check(step, sysmontap_set_config(tap, &config))
                    }
                }
                try LinkError.check(step, sysmontap_start(tap))
                while output.isOpen {
                    var rows: plist_t?
                    try LinkError.check(step, sysmontap_next_sample(tap, &rows, nil, nil))
                    // Some messages only carry totals, and the first has no usage yet.
                    guard let rows = Plist.take(rows) as? [String: Any], let loads = loads(from: rows, columns: columns) else { continue }
                    output.send(loads)
                }
            }
        }
        #endif
    }

    /// How many pictures the screen got in the last second.
    static func frames() -> AsyncThrowingStream<Int, Error> {
        #if targetEnvironment(simulator)
        return SimulatedPhone.feed(every: 1) { 58 + $0 % 3 }
        #else
        return LiveFeed.make { tunnel, output in
            try tunnel.withInstrument(step, open: graphics_new, close: graphics_free) { graphics in
                // Zero is what Xcode asks for. The answers come once a second in any case.
                try LinkError.check(step, graphics_start_sampling(graphics, 0))
                while output.isOpen {
                    var sample: UnsafeMutablePointer<IdeviceGraphicsSample>?
                    try LinkError.check(step, graphics_next_sample(graphics, &sample))
                    guard let sample else { continue }
                    defer { graphics_sample_free(sample) }
                    output.send(Int(sample.pointee.fps.rounded()))
                }
            }
        }
        #endif
    }

    private enum Column: String, CaseIterable { case pid, name, cpuUsage, physFootprint }

    #if !targetEnvironment(simulator)
    /// What this iPhone can measure about a process and about itself.
    private static func offer(over tunnel: Tunnel) throws -> (process: [String], system: [String]) {
        try tunnel.withInstrument(step, open: device_info_new, close: device_info_free) { info in
            func list(
                _ ask: (OpaquePointer, UnsafeMutablePointer<UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?>, UnsafeMutablePointer<UInt>) -> Tunnel.Failure?
            ) throws -> [String] {
                var names: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?
                var count: UInt = 0
                try LinkError.check(step, ask(info, &names, &count))
                guard let names else { return [] }
                defer { device_info_string_array_free(names, count) }
                return (0..<Int(count)).compactMap { names[$0].map { String(cString: $0) } }
            }
            return (try list(device_info_sysmon_process_attributes), try list(device_info_sysmon_system_attributes))
        }
    }
    #endif

    /// Each row lists the columns in the order they were asked for. iOS leaves out what it couldn't measure.
    /// Nil when nothing has a usage yet, which needs two measurements.
    static func loads(from rows: [String: Any], columns: [String]) -> [ProcessLoad]? {
        func place(_ column: Column) -> Int? { columns.firstIndex(of: column.rawValue) }
        let (pid, name, usage, memory) = (place(.pid), place(.name), place(.cpuUsage), place(.physFootprint))
        var hasUsage = usage == nil
        let loads = rows.values.compactMap { row -> ProcessLoad? in
            guard let values = row as? [Any] else { return nil }
            func cell(_ place: Int?) -> Any? { place.flatMap { values.indices.contains($0) ? values[$0] : nil } }
            func number(_ place: Int?) -> Double? { (cell(place) as? NSNumber)?.doubleValue ?? cell(place) as? Double }
            guard let id = number(pid), let name = cell(name) as? String else { return nil }
            let processor = number(usage)
            if processor != nil { hasUsage = true }
            return ProcessLoad(id: Int(id), name: name, processor: max(0, processor ?? 0), memory: Int(number(memory) ?? 0))
        }
        return hasUsage ? loads.sorted { ($0.processor, $0.memory) > ($1.processor, $1.memory) } : nil
    }

    private static func withCStrings<Result>(
        _ strings: [String], _ body: (UnsafePointer<UnsafePointer<CChar>?>) throws -> Result
    ) rethrows -> Result {
        let copies = strings.map { strdup($0) }
        defer { copies.forEach { free($0) } }
        return try copies.map { UnsafePointer($0) }.withUnsafeBufferPointer { try body($0.baseAddress!) }
    }
}
