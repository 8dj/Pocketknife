import Foundation
import idevice

/// Opens and closes other apps, and lifts their memory limit, the way Xcode does.
enum AppControl {
    /// Returns the number of its process. An app that runs already comes to the front.
    static func open(_ app: String, stopped: Bool = false, over tunnel: Tunnel) throws -> UInt64 {
        let step = LinkError.Step.service("open the app")
        return try with(step, tunnel) { control in
            var process: UInt64 = 0
            try LinkError.check(step, process_control_launch_app(control, app, nil, 0, nil, 0, stopped, false, &process))
            guard process > 0 else { throw LinkError(step, detail: "No process number for \(app)") }
            return process
        }
    }

    static func close(_ process: UInt64, over tunnel: Tunnel) throws {
        let step = LinkError.Step.service("close the app")
        try with(step, tunnel) { control in
            try LinkError.check(step, process_control_kill_app(control, process))
            // The iPhone doesn't confirm this one, so look whether it is gone.
            for _ in 0..<20 {
                if try running(over: tunnel)[Int(process)] == nil { return }
                Thread.sleep(forTimeInterval: 0.15)
            }
            throw LinkError(step, detail: "Process \(process) is still there")
        }
    }

    /// Lasts until the app closes.
    static func liftMemoryLimit(of process: UInt64, over tunnel: Tunnel) throws {
        let step = LinkError.Step.service("give the app more memory")
        try with(step, tunnel) { try LinkError.check(step, process_control_disable_memory_limit($0, process)) }
    }

    private static func with<Value>(_ step: LinkError.Step, _ tunnel: Tunnel, _ body: (OpaquePointer) throws -> Value) throws -> Value {
        try tunnel.withInstrument(step, open: process_control_new, close: process_control_free, body)
    }

    /// The names of everything that is running, by process number.
    static func running(over tunnel: Tunnel) throws -> [Int: String] {
        let step = LinkError.Step.service("see what is running")
        return try tunnel.withInstrument(step, open: device_info_new, close: device_info_free) { info in
            var list: UnsafeMutablePointer<UnsafeMutablePointer<IdeviceRunningProcess>?>?
            var count: UInt = 0
            try LinkError.check(step, device_info_running_processes(info, &list, &count))
            guard let list else { return [:] }
            defer { device_info_running_processes_free(list, count) }
            var names: [Int: String] = [:]
            for index in 0..<Int(count) {
                guard let process = list[index]?.pointee, let name = process.name else { continue }
                names[Int(process.pid)] = String(cString: name)
            }
            return names
        }
    }
}
