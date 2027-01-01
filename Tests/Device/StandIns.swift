import Foundation
import XCTest
import fakephone
import idevice

/// Takes the place of the app's tunnel and leads to phone.py instead of a real iPhone.
final class Tunnel {
    static let address = "10.7.0.1"
    static var services = ""
    private static let counter = NSLock()
    private static var count = 0
    /// How many tunnels are still open. Each test has to end with none.
    static var alive: Int { counter.withLock { count } }

    let adapter: OpaquePointer
    let handshake: OpaquePointer

    init() throws {
        var adapter: OpaquePointer?
        var handshake: OpaquePointer?
        guard fake_phone_connect(Self.services, &adapter, &handshake), let adapter, let handshake else {
            throw LinkError(.tunnel, detail: "The fake iPhone didn’t start")
        }
        self.adapter = adapter
        self.handshake = handshake
        Self.counter.withLock { Self.count += 1 }
    }

    deinit {
        rsd_handshake_free(handshake)
        adapter_free(adapter)
        Self.counter.withLock { Self.count -= 1 }
    }
}

enum DeviceInfo { static let isVPNOn = true }

/// Runs phone.py for the length of the tests.
final class FakePhone {
    static let shared = FakePhone()
    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()
    private var unread = ""

    private init() {
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["python3", "Tests/FakePhone/phone.py"]
        process.standardInput = input
        process.standardOutput = output
        try! process.run()
        var services: [String] = []
        while let line = nextLine(), line != "READY" { services.append(line) }
        Tunnel.services = services.joined(separator: "\n")
        atexit { FakePhone.shared.process.terminate() }
    }

    /// `ok`, `quiet`, `drop`, `deny` or `odd`.
    func behave(_ mood: String) {
        input.fileHandleForWriting.write(Data("\(mood)\n".utf8))
        while let line = nextLine(), line != "mood \(mood)" {}
    }

    /// Something from STATE in phone.py.
    func tell(_ what: String) -> Any? {
        input.fileHandleForWriting.write(Data("tell \(what)\n".utf8))
        while let line = nextLine() {
            guard line.hasPrefix("told ") else { continue }
            return try? JSONSerialization.jsonObject(with: Data(line.dropFirst(5).utf8), options: .fragmentsAllowed)
        }
        return nil
    }

    private func nextLine() -> String? {
        while true {
            if let end = unread.firstIndex(of: "\n") {
                defer { unread = String(unread[unread.index(after: end)...]) }
                return String(unread[..<end])
            }
            let data = output.fileHandleForReading.availableData
            if data.isEmpty { return nil }
            unread += String(decoding: data, as: UTF8.self)
        }
    }
}

// Older versions of Foundation on Linux don't have this yet.
extension NSLocking {
    func withLock<Value>(_ body: () throws -> Value) rethrows -> Value {
        lock()
        defer { unlock() }
        return try body()
    }
}
