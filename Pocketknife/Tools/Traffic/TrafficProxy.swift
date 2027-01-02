import Foundation
import Network

/// A proxy on the iPhone itself. Apps send their connections through it when the Wi-Fi settings say so. It passes
/// everything on unchanged, and writes down who went where. What is encrypted stays encrypted.
final class TrafficProxy: @unchecked Sendable {
    /// One connection of an app, and where it leads.
    private final class Link {
        let app: NWConnection
        var site: NWConnection?
        var start = Data()
        var visit: Int?
        var name = ""
        var host = ""
        var isAnswered = false
        /// Counts what moved, to notice when nothing does anymore.
        var moves = 0
        var endedSides = 0

        init(_ app: NWConnection) { self.app = app }
    }

    // Everything here stays on this queue.
    private let queue = DispatchQueue(label: "pocketknife.traffic", qos: .userInitiated)
    private var listener: NWListener?
    private var links: [ObjectIdentifier: Link] = [:]
    private var log = TrafficLog()
    private let onFailure: @Sendable (Error) -> Void

    /// `onFailure` is for when iOS takes the port away while it is running.
    init(onFailure: @escaping @Sendable (Error) -> Void) { self.onFailure = onFailure }

    /// What was written down so far.
    var snapshot: TrafficLog { queue.sync { log } }

    func start() async throws {
        let parameters = Self.parameters()
        // Only this iPhone may use it, not everyone on the Wi-Fi.
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: ProxyRules.port)!)
        parameters.allowLocalEndpointReuse = true
        let listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [weak self] in self?.accept($0) }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let waiting = Once(continuation)
            listener.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready: waiting.answer(.success(()))
                case .failed(let error):
                    waiting.answer(.failure(error))
                    self?.fail(error)
                case .cancelled: waiting.answer(.failure(CancellationError()))
                default: break
                }
            }
            queue.async { self.listener = listener }
            listener.start(queue: queue)
        }
    }

    /// New connections go straight to the internet from here on, because nothing answers on the port anymore.
    func stop() {
        queue.sync {
            listener?.cancel()
            listener = nil
            links.values.forEach(finish)
        }
    }

    private func fail(_ error: Error) {
        guard listener != nil else { return }
        listener = nil
        links.values.forEach(finish)
        onFailure(error)
    }

    private static func parameters() -> NWParameters {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.connectionTimeout = 30
        return NWParameters(tls: nil, tcp: tcp)
    }

    // MARK: - One connection

    private func accept(_ connection: NWConnection) {
        let link = Link(connection)
        links[ObjectIdentifier(link)] = link
        connection.stateUpdateHandler = { [weak self, weak link] state in
            guard let self, let link else { return }
            if case .failed = state { finish(link) }
        }
        connection.start(queue: queue)
        readRequest(link)
        // Apps connect ahead of time and sometimes never say a word.
        queue.asyncAfter(deadline: .now() + 60) { [weak self, weak link] in
            guard let self, let link, link.site == nil else { return }
            finish(link)
        }
    }

    private func readRequest(_ link: Link) {
        link.app.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, isComplete, error in
            guard let self, links[ObjectIdentifier(link)] != nil else { return }
            if let data { link.start.append(data) }
            switch ProxyRequest.read(link.start) {
            case .incomplete:
                if isComplete || error != nil { finish(link) } else { readRequest(link) }
            case .unusable:
                answer(link, Self.refusal("400 Bad Request"))
            case .complete(let request, let rest):
                link.start = Data()
                if request.kind == .rules { answer(link, ProxyRules.answer) } else { connect(link, request, rest) }
            }
        }
    }

    private func connect(_ link: Link, _ request: ProxyRequest, _ rest: Data) {
        link.name = AgentName.app(in: request.agent) ?? ""
        link.host = request.host
        link.visit = log.open(app: link.name, host: request.host, port: request.port, isEncrypted: request.kind == .tunnel && request.port != 80)
        let parameters = Self.parameters()
        // Otherwise it would end up right here again.
        parameters.preferNoProxies = true
        let site = NWConnection(host: NWEndpoint.Host(request.host), port: NWEndpoint.Port(rawValue: request.port)!, using: parameters)
        link.site = site
        site.stateUpdateHandler = { [weak self, weak link] state in
            guard let self, let link else { return }
            switch state {
            case .ready:
                guard !link.isAnswered else { return }
                link.isAnswered = true
                let first = request.forwarded + rest
                if !first.isEmpty {
                    count(link, sent: first.count)
                    site.send(content: first, completion: .contentProcessed { _ in })
                }
                if request.kind == .tunnel {
                    link.app.send(content: Data("HTTP/1.1 200 Connection Established\r\n\r\n".utf8), completion: .contentProcessed { _ in })
                }
                pass(link, from: link.app, to: site) { [weak self] in self?.count(link, sent: $0) }
                pass(link, from: site, to: link.app) { [weak self] in self?.count(link, received: $0) }
            case .waiting, .failed:
                // iOS would wait for better times. The app rather wants to know.
                if link.isAnswered { finish(link) } else { answer(link, Self.refusal("502 Bad Gateway")) }
            default: break
            }
        }
        site.start(queue: queue)
    }

    /// Passes everything on in one direction. The next piece is only read when the last one is on its way.
    private func pass(_ link: Link, from: NWConnection, to: NWConnection, count: @escaping (Int) -> Void) {
        from.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            guard let self, links[ObjectIdentifier(link)] != nil else { return }
            if let data, !data.isEmpty {
                count(data.count)
                to.send(content: data, completion: .contentProcessed { [weak self] error in
                    guard let self, links[ObjectIdentifier(link)] != nil else { return }
                    if error != nil { finish(link) } else if !isComplete { pass(link, from: from, to: to, count: count) }
                })
            }
            if isComplete {
                // One side has nothing more to say, and the other may still be talking.
                to.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { [weak self] _ in
                    self?.end(link)
                })
            } else if error != nil { finish(link) }
        }
    }

    private func end(_ link: Link) {
        guard links[ObjectIdentifier(link)] != nil else { return }
        link.endedSides += 1
        if link.endedSides == 2 { return finish(link) }
        let moves = link.moves
        queue.asyncAfter(deadline: .now() + 30) { [weak self, weak link] in
            guard let self, let link, link.moves == moves else { return }
            finish(link)
        }
    }

    private func count(_ link: Link, sent: Int = 0, received: Int = 0) {
        link.moves += 1
        if let visit = link.visit { log.move(visit, app: link.name, host: link.host, sent: sent, received: received) }
    }

    private func answer(_ link: Link, _ data: Data) {
        link.isAnswered = true
        link.app.send(content: data, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { [weak self] _ in
            self?.finish(link)
        })
    }

    private func finish(_ link: Link) {
        guard links.removeValue(forKey: ObjectIdentifier(link)) != nil else { return }
        if let visit = link.visit { log.close(visit) }
        link.app.cancel()
        link.site?.cancel()
    }

    /// Asks for the rules, the way iOS does before an app connects.
    static func answers() async -> Bool {
        let connection = NWConnection(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: ProxyRules.port)!, using: parameters())
        defer { connection.cancel() }
        let answer: Data? = await withCheckedContinuation { continuation in
            let waiting = Once<Data?, Never>(continuation)
            connection.stateUpdateHandler = { state in
                switch state {
                case .failed, .waiting: waiting.answer(.success(nil))
                default: break
                }
            }
            connection.start(queue: .global())
            connection.send(content: Data("GET / HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n".utf8), completion: .idempotent)
            connection.receive(minimumIncompleteLength: ProxyRules.answer.count, maximumLength: 65_536) { data, _, _, _ in waiting.answer(.success(data)) }
            DispatchQueue.global().asyncAfter(deadline: .now() + 5) { waiting.answer(.success(nil)) }
        }
        return answer == ProxyRules.answer
    }

    private static func refusal(_ status: String) -> Data {
        Data("HTTP/1.1 \(status)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8)
    }
}
