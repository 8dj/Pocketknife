import JavaScriptCore

/// One of StikDebug's scripts. Since iOS 26 apps on newer iPhones have to ask for every piece of memory
/// they want to put code in, and the script answers as long as the app runs.
enum JitScript: String, CaseIterable, Identifiable {
    case universal, legacy, maciOS, Geode

    var id: String { rawValue }

    var title: String {
        switch self {
        case .universal: return "Universal"
        case .legacy: return "Legacy"
        case .maciOS, .Geode: return rawValue
        }
    }

    var source: String? { Bundle.main.url(forResource: rawValue, withExtension: "js").flatMap { try? String(contentsOf: $0, encoding: .utf8) } }

    /// The apps StikDebug's team checked, and the script each of them needs.
    private static let known: [JitScript: Set<String>] = [
        .universal: ["Amethyst", "Andarium", "MeloNX", "XeniOS", "MeloCafe", "MeloCafé", "Manic EMU", "DukeX", "TachyonU", "touchHLE", "HyperHLE", "Applesauce", "RPCS3", "AetherPS4", "Husk", "Utsuro", "Henge", "Swipterm"],
        .legacy: ["UTM", "DolphiniOS", "Flycast", "ARMSX2 iOS"],
        .maciOS: ["maciOS"],
        .Geode: ["Geode"]
    ]

    /// Nil for apps that nobody checked. Most of them don't ask, and then nothing helps.
    static func known(for app: String) -> JitScript? { known.first { $0.value.contains(app) }?.key }

    /// Runs until the script lets the app go. Call it on a thread that may wait for hours.
    func run(with debugger: Debugger, log: @escaping (String) -> Void) throws {
        guard let source, let context = JSContext() else { throw JitError.script("The script is missing") }
        // What the library says is more useful than what JavaScript makes of it.
        var failure: Error?
        func attempt<Value>(_ work: () throws -> Value) -> Value? {
            do { return try work() } catch {
                failure = failure ?? error
                // Ends the script at this line. Holding on to `context` in here would keep it forever.
                if let current = JSContext.current() { current.exception = JSValue(newErrorFromMessage: "The debugger stopped", in: current) }
                return nil
            }
        }
        let process: @convention(block) () -> Double = { Double(debugger.process) }
        let send: @convention(block) (String) -> String = { command in attempt { try debugger.send(command) } ?? "" }
        // Addresses come as BigInt, which only survives as text.
        let prepare: @convention(block) (JSValue, JSValue) -> String = { address, size in
            attempt {
                guard let address = UInt64(address.toString()), let size = UInt64(size.toString()) else { throw JitError.script("Not an address") }
                try debugger.prepare(address: address, size: size)
                return "OK"
            } ?? ""
        }
        let note: @convention(block) (JSValue) -> Void = { log($0.toString() ?? "") }
        for (name, function) in [("get_pid", process), ("send_command", send), ("prepare_memory_region", prepare), ("log", note)] as [(String, Any)] {
            context.setObject(function, forKeyedSubscript: name as NSString)
        }
        context.evaluateScript(source)
        if let failure { throw failure }
        if let exception = context.exception { throw JitError.script(exception.toString() ?? "Unknown") }
    }
}
