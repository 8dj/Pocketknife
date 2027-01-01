import SwiftUI

/// Goes on while other apps are open, because those are what people want to capture.
@MainActor
final class CaptureModel: ObservableObject {
    static let shared = CaptureModel()

    enum Phase: Equatable { case idle, running, done, failed(Problem) }

    @Published private(set) var phase = Phase.idle
    @Published private(set) var state = CaptureState()
    /// Names like "Safari" for processes like "MobileSafari".
    @Published private(set) var names: [String: String] = [:]
    private var work: Task<Void, Never>?
    private let keepAwake = KeepAwake(required: true, usesLocation: false)

    let file = URL.temporaryDirectory.appending(path: "Pocketknife.pcap")

    func start() {
        guard phase != .running else { return }
        phase = .running
        state = CaptureState()
        keepAwake.hold()
        work = Task {
            do {
                try await Connection.shared.requireReady()
                for try await state in Self.states(writingTo: file) { self.state = state }
                phase = .done
            } catch {
                phase = Task.isCancelled ? .done : .failed(Problem(error))
            }
            keepAwake.release()
        }
        Task { if names.isEmpty { names = await AppLibrary.shared.namesByExecutable() } }
    }

    func stop() { work?.cancel() }

    private static func states(writingTo file: URL) -> AsyncThrowingStream<CaptureState, Error> {
        #if targetEnvironment(simulator)
        return SimulatedPhone.capture(to: file)
        #else
        return CaptureFeed.states(writingTo: file, mine: NetworkAddresses.own)
        #endif
    }

    func name(of process: String) -> String {
        // Process names are cut off after 16 letters.
        names[process] ?? names.first { process.count >= 16 && $0.key.hasPrefix(process) }?.value ?? ProcessName.friendly(process)
    }
}

/// Every address this iPhone has right now.
enum NetworkAddresses {
    static var own: Set<String> {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return [] }
        defer { freeifaddrs(list) }
        return Set(sequence(first: first, next: { $0.pointee.ifa_next }).compactMap { entry in
            guard let address = entry.pointee.ifa_addr else { return nil }
            switch Int32(address.pointee.sa_family) {
            case AF_INET:
                return address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { withUnsafeBytes(of: $0.pointee.sin_addr) { Packet.text(Array($0)[...]) } }
            case AF_INET6:
                return address.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { withUnsafeBytes(of: $0.pointee.sin6_addr) { Packet.text(Array($0)[...]) } }
            default: return nil
            }
        })
    }
}
