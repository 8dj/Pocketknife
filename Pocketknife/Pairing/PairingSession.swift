import Foundation
import Network

/// One attempt at pairing this iPhone with itself, from start to finish.
@MainActor
final class PairingSession: ObservableObject {
    enum Phase: Equatable {
        case idle
        case waiting
        case code(String)
        case paired
        case failed(String)
    }

    @Published private(set) var phase: Phase = .idle
    /// False when the code can only be seen in the app.
    @Published private(set) var showsCodeOutside = true

    #if targetEnvironment(simulator)
    private typealias Host = SimulatedPairingHost
    #else
    private typealias Host = PairingHost
    #endif

    private let display = CodeDisplay()
    private let keepAwake = KeepAwake(required: true)
    private var host: Host?
    private var service: NetService?
    private var task: Task<Void, Never>?

    func start() {
        guard task == nil else { return }
        phase = .waiting
        task = Task {
            await run()
            task = nil
        }
    }

    func cancel() {
        task?.cancel()
        host?.cancel()
        cleanUp()
        phase = .idle
    }

    func retry() {
        guard task == nil else { return }
        start()
    }

    private func run() async {
        defer { cleanUp() }
        do {
            guard await LocalNetworkPermission.request() else {
                phase = .failed("Pocketknife needs Local Network access to pair. Turn it on in Settings, then try again.")
                return
            }
            try Task.checkCancellation()
            showsCodeOutside = await display.prepare()
            keepAwake.hold()

            let host = try Host()
            self.host = host
            advertise(host.advertisement)

            let file = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, Error>) in
                DispatchQueue.global(qos: .userInitiated).async {
                    continuation.resume(with: Result {
                        try host.waitForPairing { code in
                            Task { @MainActor in self.received(code) }
                        }
                    })
                }
            }
            try Task.checkCancellation()
            try PairingFile.save(file)
            phase = .paired
            Connection.shared.checkAgain()
        } catch is CancellationError {
            phase = .idle
        } catch PairingHost.Failure.cancelled {
            phase = .idle
        } catch {
            NSLog("[Pocketknife] Pairing failed: %@", String(describing: error))
            phase = .failed(error.localizedDescription)
        }
    }

    private func received(_ code: String) {
        guard phase == .waiting else { return }
        phase = .code(code)
        display.show(code)
    }

    private func advertise(_ advertisement: PairingHost.Advertisement) {
        let service = NetService(
            domain: "", type: PairingHost.serviceType,
            name: advertisement.serviceName, port: Int32(advertisement.port)
        )
        service.setTXTRecord(NetService.data(fromTXTRecord: advertisement.record))
        service.publish()
        self.service = service
    }

    private func cleanUp() {
        service?.stop()
        service = nil
        host = nil
        display.finish()
        keepAwake.release()
    }
}

/// iOS has no direct way to ask for Local Network access. Looking for a service of our own
/// brings up the question, and finding it means the answer was yes.
@MainActor
private final class LocalNetworkPermission {
    private static let probe = "_pocketknife._tcp"

    private var browser: NWBrowser?
    private var listener: NWListener?
    private var continuation: CheckedContinuation<Bool, Never>?

    static func request() async -> Bool {
        #if targetEnvironment(simulator)
        // The Mac decides there, not iOS.
        return true
        #else
        let permission = LocalNetworkPermission()
        return await permission.run()
        #endif
    }

    private func run() async -> Bool {
        await withCheckedContinuation { continuation in
            self.continuation = continuation
            let parameters = NWParameters.tcp
            parameters.includePeerToPeer = true

            let listener = try? NWListener(using: parameters)
            listener?.service = NWListener.Service(name: UUID().uuidString, type: Self.probe)
            listener?.newConnectionHandler = { $0.cancel() }
            listener?.stateUpdateHandler = { _ in }
            self.listener = listener

            let browser = NWBrowser(for: .bonjour(type: Self.probe, domain: nil), using: parameters)
            browser.browseResultsChangedHandler = { results, _ in
                guard !results.isEmpty else { return }
                MainActor.assumeIsolated { self.finish(true) }
            }
            browser.stateUpdateHandler = { state in
                guard case .failed = state else { return }
                MainActor.assumeIsolated { self.finish(false) }
            }
            self.browser = browser

            listener?.start(queue: .main)
            browser.start(queue: .main)
            // Long enough to read the question and answer it.
            DispatchQueue.main.asyncAfter(deadline: .now() + 45) {
                MainActor.assumeIsolated { self.finish(false) }
            }
        }
    }

    private func finish(_ isAllowed: Bool) {
        guard let continuation else { return }
        self.continuation = nil
        browser?.cancel()
        listener?.cancel()
        browser = nil
        listener = nil
        continuation.resume(returning: isAllowed)
    }
}
