import Foundation
import idevice

/// What a JIT script may ask for.
protocol Debugger: AnyObject {
    var process: UInt64 { get }
    /// Speaks the language of Apple's debugserver and waits for the answer.
    func send(_ command: String) throws -> String
    /// Touches every page of a region. From then on iOS accepts code that the app writes there.
    func prepare(address: UInt64, size: UInt64) throws
}

enum JitError: LocalizedError, Equatable {
    case refused
    case appClosed
    case script(String)

    var errorDescription: String? {
        switch self {
        case .refused: return "iOS didn’t let the debugger in. The app has to be signed with a development certificate."
        case .appClosed: return "The app closed before JIT was on."
        case .script: return "The app and the JIT script didn’t understand each other. It may need another script, or a newer version of the app."
        }
    }
}

/// A conversation with the iPhone's debugserver about one app.
final class DebugSession: Debugger {
    static let step = LinkError.Step.service("turn on JIT")

    let process: UInt64
    private let proxy: OpaquePointer
    private(set) var isAttached = false

    init(_ proxy: OpaquePointer, process: UInt64) throws {
        self.proxy = proxy
        self.process = process
        // Without this every packet is confirmed, which takes twice as long.
        try LinkError.check(Self.step, debug_proxy_send_ack(proxy))
        try LinkError.check(Self.step, debug_proxy_send_ack(proxy))
        _ = try ask("QStartNoAckMode")
        debug_proxy_set_ack_mode(proxy, 0)
        // If the connection breaks, the app should go on and not be killed. Not every version knows this.
        _ = try ask("QSetDetachOnError:1")
    }

    func send(_ command: String) throws -> String {
        let answer = try ask(command)
        // The app is gone, so nothing that follows would get an answer that makes sense.
        if let kind = answer.first, kind == "X" || kind == "W" {
            isAttached = false
            throw JitError.appClosed
        }
        if command.hasPrefix("vAttach;") {
            guard Self.isStop(answer) else { throw JitError.refused }
            isAttached = true
        } else if command == "D", answer == "OK" {
            isAttached = false
        }
        return answer
    }

    /// The app has JIT from this moment on, even after the debugger leaves.
    func attach() throws { _ = try send("vAttach;\(String(process, radix: 16))") }

    /// Lets the app go on by itself.
    func leave() throws {
        guard isAttached else { return }
        guard try send("D") == "OK" else { throw LinkError(Self.step, detail: "The debugger didn’t leave") }
    }

    func prepare(address: UInt64, size: UInt64) throws {
        let page: UInt64 = 16_384, pages = size / page + (size % page == 0 ? 0 : 1)
        for start in stride(from: 0, to: pages, by: 128) {
            let batch = start..<min(start + 128, pages)
            let bytes = batch.flatMap { Array(Self.packet("M\(String(address + $0 * page, radix: 16)),1:69").utf8) }
            try LinkError.check(Self.step, debug_proxy_send_raw(proxy, bytes, UInt(bytes.count)))
            for _ in batch {
                var answer: UnsafeMutablePointer<CChar>?
                let error = debug_proxy_read_response(proxy, &answer)
                if let answer { idevice_string_free(answer) }
                try LinkError.check(Self.step, error)
            }
        }
    }

    private func ask(_ command: String) throws -> String {
        guard let request = debugserver_command_new(command, nil, 0) else { throw LinkError(Self.step, detail: "No command") }
        defer { debugserver_command_free(request) }
        var answer: UnsafeMutablePointer<CChar>?
        let error = debug_proxy_send_command(proxy, request, &answer)
        defer { if let answer { idevice_string_free(answer) } }
        try LinkError.check(Self.step, error)
        return answer.map { String(cString: $0) } ?? ""
    }

    /// "T05thread:…" or "S11": a signal stopped the app, which is what attaching does.
    static func isStop(_ answer: String) -> Bool {
        if answer == "OK" { return true }
        guard let kind = answer.first, kind == "S" || kind == "T" else { return false }
        let signal = answer.dropFirst().prefix(2)
        return signal.count == 2 && UInt8(signal, radix: 16) != nil
    }

    /// A dollar sign, the text, a hash, and the sum of the letters in two digits.
    static func packet(_ text: String) -> String {
        let sum = String(text.utf8.reduce(UInt8(0), &+), radix: 16)
        return "$\(text)#\(sum.count == 1 ? "0" : "")\(sum)"
    }
}

extension DebugSession {
    /// Starts the app with the debugger attached, lets `work` do its part, and leaves. Returns the app's process.
    static func run(
        _ app: String, over tunnel: Tunnel, started: (UInt64) -> Void = { _ in }, _ work: (DebugSession) throws -> Void = { try $0.attach() }
    ) throws -> UInt64 {
        // First the debugger, so the app isn't left frozen when there is none.
        try tunnel.with(step, open: debug_proxy_connect_rsd, close: debug_proxy_free) { proxy in
            let process = try AppControl.open(app, stopped: true, over: tunnel)
            do {
                let session = try DebugSession(proxy, process: process)
                started(process)
                try work(session)
                try session.leave()
            } catch {
                // It would stay a frozen white screen otherwise.
                try? AppControl.close(process, over: tunnel)
                throw error
            }
            return process
        }
    }
}
