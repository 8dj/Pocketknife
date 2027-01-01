import Foundation

/// Measures the connection against Cloudflare's servers, which are close to almost everyone.
final class SpeedTest: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    enum Step: Equatable { case ping, download, upload }

    struct Result: Equatable {
        var ping: Double?
        var download: Double?
        var upload: Double?
    }

    private static let base = "https://speed.cloudflare.com"
    private let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        return queue
    }()
    private lazy var session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        // This tool is about the Wi-Fi, and it would eat a phone plan.
        configuration.allowsCellularAccess = false
        configuration.timeoutIntervalForRequest = 10
        configuration.httpMaximumConnectionsPerHost = 8
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: configuration, delegate: self, delegateQueue: queue)
    }()

    // Only touched on `queue`.
    private var meter = SpeedMeter()
    private var start = Date()
    private var failure: Error?
    private var report: ((Double) -> Void)?

    deinit { session.invalidateAndCancel() }

    /// Runs the three parts one after another and says how each is going.
    func run(_ update: @escaping @MainActor (Step, Double?) -> Void) async throws -> Result {
        var result = Result()
        await update(.ping, nil)
        result.ping = try await ping()
        await update(.ping, result.ping)
        for step in [Step.download, .upload] {
            try Task.checkCancellation()
            await update(step, nil)
            let speed = try await measure(step) { speed in Task { @MainActor in update(step, speed) } }
            if step == .download { result.download = speed } else { result.upload = speed }
            await update(step, speed)
        }
        return result
    }

    private func ping() async throws -> Double? {
        let address = URL(string: Self.base + "/__down?bytes=0")!
        var times: [Double] = []
        for attempt in 0..<9 {
            let start = ContinuousClock.now
            _ = try await session.data(from: address)
            // The first one also sets up the connection.
            if attempt > 0 { times.append((ContinuousClock.now - start) / .milliseconds(1)) }
        }
        return times.median
    }

    /// Several transfers at once fill a fast connection better than one.
    private func measure(_ step: Step, _ report: @escaping (Double) -> Void) async throws -> Double? {
        await onQueue {
            self.meter = SpeedMeter()
            self.start = Date()
            self.failure = nil
            self.report = report
        }
        let tasks = (0..<5).map { _ in transfer(step) }
        tasks.forEach { $0.resume() }
        defer { tasks.forEach { $0.cancel() } }
        try await Task.sleep(for: .seconds(7))
        let (speed, failure) = await onQueue {
            self.report = nil
            return (self.meter.speed, self.failure)
        }
        if speed == nil, let failure { throw failure }
        return speed
    }

    private func transfer(_ step: Step) -> URLSessionTask {
        if step == .download { return session.dataTask(with: URL(string: Self.base + "/__down?bytes=99000000")!) }
        var request = URLRequest(url: URL(string: Self.base + "/__up")!)
        request.httpMethod = "POST"
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        return session.uploadTask(with: request, from: Data(count: 60_000_000))
    }

    private func onQueue<Value>(_ work: @escaping () -> Value) async -> Value {
        await withCheckedContinuation { continuation in queue.addOperation { continuation.resume(returning: work()) } }
    }

    private func count(_ bytes: Int64) {
        guard let report else { return }
        meter.add(bytes: bytes, at: Date().timeIntervalSince(start))
        if let speed = meter.speed { report(speed) }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) { count(Int64(data.count)) }

    func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData sent: Int64, totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        count(sent)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error, (error as? URLError)?.code != .cancelled { failure = error }
    }
}
