import SwiftUI

/// Follows one of the iPhone's live feeds for as long as its page is open, and says how that is going.
@MainActor
final class FeedRunner: ObservableObject {
    enum Phase: Equatable {
        case waiting
        case live
        case failed(Problem)
    }

    @Published private(set) var phase = Phase.waiting
    /// Changes when the feed has to start over, for `task(id:)`.
    @Published private(set) var attempt = 0

    var problem: Problem? {
        if case .failed(let problem) = phase { return problem }
        return nil
    }

    func retry() {
        phase = .waiting
        attempt += 1
    }

    /// Ends when the task around it is cancelled or something goes wrong.
    func run<Value>(_ feed: () -> AsyncThrowingStream<Value, Error>, receive: (Value) -> Void) async {
        if problem != nil { phase = .waiting }
        do {
            try await Connection.shared.requireReady()
            for try await value in feed() {
                receive(value)
                if phase != .live { phase = .live }
            }
        } catch {
            guard !Task.isCancelled, !(error is CancellationError) else { return }
            NSLog("[Pocketknife] A feed failed: %@", String(describing: error))
            phase = .failed(Problem(error))
        }
    }
}

extension View {
    /// Runs `work` while this page is on screen and the app is open. In the background iOS freezes the app
    /// and its connection dies, so everything starts over on the way back.
    func whileOpen(_ runner: FeedRunner, _ work: @escaping () async -> Void) -> some View {
        modifier(WhileOpen(runner: runner, work: work))
    }
}

private struct WhileOpen: ViewModifier {
    @ObservedObject var runner: FeedRunner
    let work: () async -> Void
    @Environment(\.scenePhase) private var scenePhase

    private struct Turn: Equatable {
        let attempt: Int
        let isOpen: Bool
    }

    func body(content: Content) -> some View {
        content.task(id: Turn(attempt: runner.attempt, isOpen: scenePhase != .background)) {
            if scenePhase != .background { await work() }
        }
    }
}
