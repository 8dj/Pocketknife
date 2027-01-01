import Foundation
import idevice

/// One line of what the iPhone writes down about itself.
struct LogLine: Identifiable, Equatable {
    enum Level: Equatable { case normal, debug, error }

    let id: Int
    let time: Date
    let process: String
    let level: Level
    let text: String
    let subsystem: String?
}

enum LogFeed {
    private static let step = LinkError.Step.service("read its log")

    /// Lines arrive by the hundred, so they come in small batches.
    static func batches(every seconds: TimeInterval = 0.25) -> AsyncThrowingStream<[LogLine], Error> {
        #if targetEnvironment(simulator)
        return SimulatedPhone.feed(every: seconds, SimulatedPhone.log)
        #else
        return LiveFeed.make(keepingNewest: 64) { tunnel, output in
            var client: OpaquePointer?
            try LinkError.check(step, os_trace_relay_connect_rsd(tunnel.adapter, tunnel.handshake, &client))
            guard let client else { throw LinkError(step, detail: "No log service") }
            // Starting takes the client over, also when it fails.
            var receiver: OpaquePointer?
            try LinkError.check(step, os_trace_relay_start_trace(client, &receiver, nil))
            guard let receiver else { throw LinkError(step, detail: "No log") }
            defer { os_trace_relay_receiver_free(receiver) }

            var batch: [LogLine] = []
            var number = 0
            var lastSent = ContinuousClock.now
            while output.isOpen {
                var entry: UnsafeMutablePointer<OsTraceLog>?
                try LinkError.check(step, os_trace_relay_next(receiver, &entry))
                if let entry {
                    batch.append(LogLine(id: number, entry: entry.pointee))
                    number += 1
                    os_trace_relay_free_log(entry)
                }
                if ContinuousClock.now - lastSent > .seconds(seconds), !batch.isEmpty {
                    output.send(batch)
                    batch.removeAll(keepingCapacity: true)
                    lastSent = .now
                }
            }
        }
        #endif
    }
}

private extension LogLine {
    init(id: Int, entry: OsTraceLog) {
        func text(_ pointer: UnsafePointer<CChar>?) -> String { pointer.map { String(cString: $0) } ?? "" }
        let path = text(entry.filename)
        self.id = id
        time = Date(timeIntervalSince1970: TimeInterval(entry.timestamp))
        process = path.split(separator: "/").last.map(String.init) ?? "iOS"
        switch entry.level {
        case 10, 11: level = .error
        case 2: level = .debug
        default: level = .normal
        }
        self.text = text(entry.message)
        subsystem = entry.label.map { text($0.pointee.subsystem) }
    }
}
