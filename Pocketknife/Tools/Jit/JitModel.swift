import SwiftUI

/// Whether and how JIT works on this iPhone.
enum JitSupport {
    /// The newest iOS this is known to work on. Apple changes the rules with almost every version.
    static let newest = 27

    static var isKnown: Bool { ProcessInfo.processInfo.operatingSystemVersion.majorVersion <= newest }

    static var needsScript: Bool {
        needsScript(device: DeviceInfo.identifier, major: ProcessInfo.processInfo.operatingSystemVersion.majorVersion)
    }

    /// On these iPhones a part of the chip that not even iOS can overrule checks all code. Letting a
    /// debugger in once isn't enough there.
    static func needsScript(device: String, major: Int) -> Bool {
        guard major >= 26 else { return false }
        let isPad = device.hasPrefix("iPad"), numbers = device.drop { !$0.isNumber }.split(separator: ",").compactMap { Int($0) }
        guard isPad || device.hasPrefix("iPhone"), numbers.count == 2 else { return false }
        let version = (numbers[0], numbers[1])
        if major >= 27 { return !(isPad && version >= (8, 11) && version <= (8, 12)) }
        return version >= (14, isPad ? 5 : 2)
    }
}

/// JIT goes on while the other app is open, so it doesn't belong to the page.
@MainActor
final class JitModel: ObservableObject {
    static let shared = JitModel()

    enum Phase: Equatable {
        case starting
        /// The app has it. With a script, that one keeps answering.
        case on(process: UInt64)
        case failed(Problem)
    }

    @Published private(set) var phases: [String: Phase] = [:]
    /// What the script of each app said, for bug reports.
    private(set) var logs: [String: [String]] = [:]
    private var tunnels: [String: Tunnel] = [:]
    private let keepAwake = KeepAwake(required: true)
    private var busy = 0

    // MARK: - Scripts

    func script(for app: InstalledApp) -> JitScript {
        UserDefaults.standard.string(forKey: "jitScript.\(app.id)").flatMap(JitScript.init) ?? JitScript.known(for: app.name) ?? .universal
    }

    func use(_ script: JitScript?, for app: InstalledApp) {
        objectWillChange.send()
        UserDefaults.standard.set(script?.rawValue, forKey: "jitScript.\(app.id)")
    }

    // MARK: - On and off

    func start(_ app: InstalledApp) {
        guard phases[app.id] != .starting else { return }
        phases[app.id] = .starting
        logs[app.id] = []
        let script = JitSupport.needsScript ? script(for: app) : nil
        // The other app covers this one, and a script has to go on answering it.
        busy += 1
        keepAwake.hold()
        Task {
            do {
                try await Connection.shared.requireReady()
                let process = try await run(app, script)
                phases[app.id] = .on(process: process)
            } catch {
                switch phases[app.id] {
                // Closing the app is the normal way to end it, from here or by hand.
                case nil: break
                case .on where error as? JitError == .appClosed: phases[app.id] = nil
                default: phases[app.id] = .failed(Problem(error, log: logs[app.id]))
                }
            }
            tunnels[app.id] = nil
            busy -= 1
            if busy == 0 { keepAwake.release() }
        }
    }

    private func run(_ app: InstalledApp, _ script: JitScript?) async throws -> UInt64 {
        #if targetEnvironment(simulator)
        try await Task.sleep(for: .seconds(1))
        if app.name == "Harbor" { throw JitError.refused }
        return 420
        #else
        let heart = script == nil ? nil : Heartbeat()
        heart?.start()
        defer { heart?.stop() }
        return try await withCheckedThrowingContinuation { answer in
            let thread = Thread { [self] in
                answer.resume(with: Result {
                    let tunnel = try Tunnel()
                    DispatchQueue.main.async { self.tunnels[app.id] = tunnel }
                    return try DebugSession.run(app.id, over: tunnel, work: { session in
                        guard let script else { return try session.attach() }
                        try script.run(with: session) { line in DispatchQueue.main.async { self.note(line, for: app.id) } }
                    }, started: { process in
                        if script != nil { DispatchQueue.main.async { self.phases[app.id] = .on(process: process) } }
                    })
                })
            }
            thread.name = "Pocketknife JIT"
            thread.stackSize = 4 << 20
            thread.qualityOfService = .userInitiated
            thread.start()
        }
        #endif
    }

    private func note(_ line: String, for app: String) {
        logs[app, default: []].append(line)
        if logs[app, default: []].count > 300 { logs[app]?.removeFirst(100) }
    }

    /// JIT can't be taken away from an app that has it, so this closes it.
    func stop(_ app: InstalledApp) {
        guard case .on(let process) = phases[app.id] else { return }
        phases[app.id] = nil
        Task {
            #if !targetEnvironment(simulator)
            do { try await Tunnel.run { try AppControl.close(process, over: $0) } } catch { phases[app.id] = .failed(Problem(error)) }
            #endif
        }
    }

    /// Apps that were closed in the meantime lost it.
    func refresh() async {
        #if !targetEnvironment(simulator)
        guard phases.values.contains(where: { if case .on = $0 { return true } else { return false } }),
              let running = try? await Tunnel.run(AppControl.running) else { return }
        for (app, phase) in phases { if case .on(let process) = phase, running[Int(process)] == nil { phases[app] = nil } }
        #endif
    }
}
