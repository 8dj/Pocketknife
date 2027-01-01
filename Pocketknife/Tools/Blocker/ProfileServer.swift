import Foundation
import Network

/// iOS only takes profiles from a website, so this is one, on the iPhone itself and only for a minute.
final class ProfileServer: @unchecked Sendable {
    private let queue = DispatchQueue(label: "pocketknife.profile-server")
    private let answer: Data
    private var listener: NWListener?

    init(profile: Data) {
        answer = BlockProfile.webAnswer(with: profile)
    }

    /// Starts it and returns its address.
    func start() async throws -> URL {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: parameters)
        self.listener = listener
        listener.newConnectionHandler = { [weak self] in self?.serve($0) }
        let port: UInt16 = try await withCheckedThrowingContinuation { continuation in
            var isWaiting = true
            listener.stateUpdateHandler = { [queue] state in
                dispatchPrecondition(condition: .onQueue(queue))
                guard isWaiting else { return }
                switch state {
                case .ready:
                    isWaiting = false
                    continuation.resume(returning: listener.port?.rawValue ?? 0)
                case .failed(let error):
                    isWaiting = false
                    continuation.resume(throwing: error)
                case .cancelled:
                    isWaiting = false
                    continuation.resume(throwing: CancellationError())
                default:
                    break
                }
            }
            listener.start(queue: queue)
        }
        queue.asyncAfter(deadline: .now() + 60) { [weak self] in self?.stop() }
        return URL(string: "http://127.0.0.1:\(port)/Pocketknife.mobileconfig")!
    }

    func stop() { listener?.cancel() }

    private func serve(_ connection: NWConnection) {
        connection.start(queue: queue)
        // The question doesn't matter, there is only one answer.
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [answer] _, _, _, _ in
            connection.send(content: answer, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
                connection.cancel()
            })
        }
    }
}
