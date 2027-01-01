import Foundation
import idevice

struct CaptureState: Equatable {
    var packets = 0
    var bytes: UInt64 = 0
    var rows: [CaptureLedger.Row] = []
    /// The file is as big as it gets.
    var isFull = false
}

enum CaptureFeed {
    private static let step = LinkError.Step.service("capture packets")
    /// Enough for hours of browsing, and small enough to share.
    static let largestFile: UInt64 = 250_000_000

    /// Writes every packet to `file`, and says how far it is a few times a second.
    static func states(writingTo file: URL, mine: Set<String>) -> AsyncThrowingStream<CaptureState, Error> {
        LiveFeed.make { tunnel, output in
            try Data(CaptureFile.head).write(to: file)
            let handle = try FileHandle(forWritingTo: file)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try tunnel.with(step, open: pcapd_connect_rsd, close: pcapd_client_free) { client in
                output.send(CaptureState())
                var ledger = CaptureLedger(mine: mine), waiting: [UInt8] = [], written: UInt64 = 0, last = Date.distantPast
                // The newest packets are still on their way to the file when somebody taps Stop.
                defer { try? handle.write(contentsOf: waiting) }
                while output.isOpen {
                    var next: UnsafeMutablePointer<DevicePacketHandle>?
                    try LinkError.check(step, pcapd_next_packet(client, &next))
                    guard let next else { continue }
                    defer { pcapd_device_packet_free(next) }
                    let found = next.pointee
                    if let data = found.data, let packet = Packet(frame: Array(UnsafeBufferPointer(start: data, count: Int(found.data_len)))) {
                        let name = found.comm.map { String(cString: $0) } ?? ""
                        if try ledger.add(packet, process: name.isEmpty ? "iOS" : name) {
                            waiting += CaptureFile.entry(packet.bytes, seconds: found.seconds, microseconds: found.microseconds)
                        }
                    }
                    guard last.timeIntervalSinceNow < -0.3 || waiting.count > 1_000_000 else { continue }
                    try handle.write(contentsOf: waiting)
                    written += UInt64(waiting.count)
                    waiting = []
                    last = .now
                    output.send(CaptureState(packets: ledger.packets, bytes: ledger.bytes, rows: ledger.rows, isFull: written > largestFile))
                    if written > largestFile { return }
                }
            }
        }
    }
}
