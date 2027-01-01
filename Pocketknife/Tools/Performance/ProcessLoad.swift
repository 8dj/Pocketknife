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
            let columns = ["pid", "name", "cpuUsage", "physFootprint"]
            try tunnel.withInstrument(step, open: sysmontap_new, close: sysmontap_free) { tap in
                try withCStrings(columns) { names in
                    var config = IdeviceSysmontapConfig(
                        interval_ms: UInt32(seconds * 1_000),
                        process_attributes: names, process_attributes_count: UInt(columns.count),
                        system_attributes: nil, system_attributes_count: 0
                    )
                    try LinkError.check(step, sysmontap_set_config(tap, &config))
                }
                try LinkError.check(step, sysmontap_start(tap))
                while output.isOpen {
                    var rows: plist_t?
                    try LinkError.check(step, sysmontap_next_sample(tap, &rows, nil, nil))
                    // Some messages only carry totals.
                    guard let rows = Plist.take(rows) as? [String: Any] else { continue }
                    output.send(loads(from: rows))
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
                try LinkError.check(step, graphics_start_sampling(graphics, 1))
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

    /// Each row lists the columns in the order they were asked for. iOS leaves out what it couldn't measure.
    static func loads(from rows: [String: Any]) -> [ProcessLoad] {
        rows.values.compactMap { row -> ProcessLoad? in
            guard let values = row as? [Any], values.count >= 4,
                  let id = (values[0] as? NSNumber)?.intValue ?? values[0] as? Int,
                  let name = values[1] as? String else { return nil }
            func number(_ value: Any) -> Double? { (value as? NSNumber)?.doubleValue ?? value as? Double }
            return ProcessLoad(id: id, name: name, processor: max(0, number(values[2]) ?? 0), memory: Int(number(values[3]) ?? 0))
        }
        .sorted { ($0.processor, $0.memory) > ($1.processor, $1.memory) }
    }

    private static func withCStrings<Result>(
        _ strings: [String], _ body: (UnsafePointer<UnsafePointer<CChar>?>) throws -> Result
    ) rethrows -> Result {
        let copies = strings.map { strdup($0) }
        defer { copies.forEach { free($0) } }
        return try copies.map { UnsafePointer($0) }.withUnsafeBufferPointer { try body($0.baseAddress!) }
    }
}
