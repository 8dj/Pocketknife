import Foundation
import XCTest

/// Runs the app's device code against phone.py, through the same library the app uses.
final class DeviceTests: XCTestCase {
    private let phone = FakePhone.shared

    override func setUp() {
        phone.behave("ok")
        SharedTunnel.patience = 0.1
        Tunnel.pauses = [0.01, 0.01]
    }

    override func tearDown() {
        // Every feed has to let go of the connection soon after nobody listens anymore.
        for _ in 0..<60 where Tunnel.alive > 0 { Thread.sleep(forTimeInterval: 0.05) }
        XCTAssertEqual(Tunnel.alive, 0, "The connection stayed open")
    }

    func testBattery() async throws {
        let readings = try await first(2, of: BatteryFeed.readings(every: 0.1))
        let battery = try XCTUnwrap(readings.last)
        XCTAssertEqual(battery.percent, 82)
        XCTAssertEqual(battery.health, 96)
        XCTAssertEqual(battery.cycles, 214)
        XCTAssertEqual(battery.temperature, 31.2)
        XCTAssertEqual(try XCTUnwrap(battery.watts), 17.9, accuracy: 0.1)
        XCTAssertEqual(battery.chargerWatts, 20)
        XCTAssertTrue(battery.isCharging)
    }

    /// As iOS 27.2 tells it: other names, other places, and the temperature somewhere else.
    func testBatteryOnNewerVersions() async throws {
        phone.behave("newer")
        let readings = try await first(1, of: BatteryFeed.readings(every: 0.1))
        let battery = try XCTUnwrap(readings.last)
        XCTAssertEqual(battery.temperature, 26.69)
        XCTAssertEqual(battery.fullCharge, 4_650)
        XCTAssertEqual(battery.designCapacity, 4_830)
        XCTAssertEqual(battery.health, 96)
        XCTAssertEqual(battery.percent, 100)
        XCTAssertTrue(battery.isFull && battery.isPluggedIn && !battery.isCharging)
    }

    func testARefusalIsReported() async throws {
        phone.behave("deny")
        await expectFailure(BatteryFeed.readings(every: 0.1)) { $0.errorDescription?.contains("read the battery") == true }
    }

    func testProcesses() async throws {
        let samples = try await first(3, of: PerformanceFeed.processes(every: 0.1))
        let loads = try XCTUnwrap(samples.last)
        XCTAssertEqual(loads.prefix(3).map(\.name), ["MobileSafari", "Kite", "kernel_task"])
        XCTAssertEqual(loads.count, 604)
        XCTAssertEqual(loads[0].processor, 84)
        XCTAssertEqual(loads[1].memory, 1_500_000_000)
        XCTAssertEqual(loads.last?.name, "locationd", "iOS leaves out what it couldn’t measure")
        XCTAssertEqual(samples.first?.first?.processor, 84, "The first measurement has no usage, so it isn’t shown")
    }

    func testFrames() async throws {
        let frames = try await first(3, of: PerformanceFeed.frames())
        XCTAssertEqual(frames.last, 60)
    }

    func testLog() async throws {
        let lines = try await first(3, of: LogFeed.batches(every: 0.1)).flatMap { $0 }
        XCTAssertGreaterThan(lines.count, 20)
        XCTAssertEqual(lines.map(\.id), Array(0..<lines.count), "Lines are missing or out of order")
        let game = try XCTUnwrap(lines.first { $0.process == "Kite" })
        XCTAssertEqual(game.text, "Loaded level 0")
        XCTAssertEqual(game.level, .normal)
        XCTAssertEqual(game.subsystem, "com.example.kite")
        XCTAssertEqual(game.time.timeIntervalSinceNow, 0, accuracy: 5)
        let problem = try XCTUnwrap(lines.first { $0.process == "locationd" && $0.level == .error })
        XCTAssertEqual(problem.text, "Couldn’t get a fix é")
        XCTAssertNil(problem.subsystem)
        XCTAssertEqual(lines.first { $0.process == "kernel" }?.level, .debug)

        let activity = try XCTUnwrap(lines.first { $0.text == "CL: Incoming message" })
        XCTAssertEqual(activity.process, "locationd")
        XCTAssertEqual(activity.time, Date(timeIntervalSince1970: 1_791_783_934))
        XCTAssertNil(activity.subsystem)
        let real = try XCTUnwrap(lines.first { $0.text == "Processing events" })
        XCTAssertEqual(real.process, "runningboardd")
        XCTAssertEqual(real.level, .debug)
        XCTAssertEqual(real.subsystem, "com.apple.runningboard")
        let long = try XCTUnwrap(lines.first { $0.text.hasPrefix("longlong") })
        XCTAssertEqual(long.text.count, 80_000)
        XCTAssertEqual(long.subsystem, "com.example.long")
    }

    func testOddLogLines() async throws {
        phone.behave("odd")
        let lines = try await first(3, of: LogFeed.batches(every: 0.1)).flatMap { $0 }
        XCTAssertTrue(lines.contains { $0.text == "zero inside" }, "A zero byte in a message")
        XCTAssertTrue(lines.contains { $0.text.isEmpty }, "An empty message")
        XCTAssertTrue(lines.contains { $0.text == "user action" && $0.level == .normal }, "A level the library doesn’t know")
    }

    func testTraffic() async throws {
        var ledger = TrafficLedger(ownProcess: 999)
        for events in try await first(20, of: TrafficFeed.events()) { events.forEach { ledger.add($0) } }
        XCTAssertEqual(ledger.ranking.map(\.id), [420, 310])
        XCTAssertEqual(ledger.ranking[0].places.map(\.address), ["93.184.216.34"])
        XCTAssertEqual(ledger.ranking[1].bytes, 300)
        XCTAssertNil(ledger.users[999], "Pocketknife counted itself")
        let names = try await Tunnel.run(AppControl.running)
        XCTAssertEqual(names[420], "Kite")
        XCTAssertEqual(names.count, 4)
    }

    func testOldConnectionsOnlyCountFromNowOn() {
        var ledger = TrafficLedger(ownProcess: 1)
        ledger.isListingOldConnections = true
        ledger.add(.opened(connection: 7, process: 50, address: "8.8.8.8", port: 443))
        ledger.add(.moved(connection: 7, received: 5_000_000, sent: 0))
        ledger.isListingOldConnections = false
        XCTAssertEqual(ledger.totalBytes, 0)
        ledger.add(.moved(connection: 7, received: 5_000_100, sent: 20))
        ledger.add(.opened(connection: 8, process: 50, address: "9.9.9.9", port: 443))
        ledger.add(.moved(connection: 8, received: 30, sent: 0))
        // The same number again, for a new connection.
        ledger.add(.moved(connection: 8, received: 10, sent: 0))
        XCTAssertEqual(ledger.totalBytes, 160)
        XCTAssertEqual(ledger.ranking.first?.places.map(\.bytes), [120, 40])
        for address in ["10.7.0.1", "fe80::1", "127.0.0.1", "fd12::1", "ff02::fb", "224.0.0.251", "::1", ""] {
            XCTAssertFalse(TrafficLedger.isOutside(address), address)
        }
        for address in ["192.168.1.1", "17.253.144.10", "2a00:1450:4009::200e"] { XCTAssertTrue(TrafficLedger.isOutside(address), address) }
    }

    func testTheLogBook() {
        func line(_ id: Int, _ process: String, _ text: String, _ level: LogLine.Level = .normal) -> LogLine {
            LogLine(id: id, time: Date(timeIntervalSince1970: 0), process: process, level: level, text: text, subsystem: nil)
        }
        var book = LogBook()
        book.add([line(0, "Kite", "Hello"), line(1, "locationd", "No fix", .error)])
        book.add([line(2, "Kite", "Level 2")])
        XCTAssertEqual(book.shown.map(\.id), [2, 1, 0], "The newest line comes first")
        XCTAssertEqual(book.processes, ["Kite", "locationd"])
        book.filter = .errors
        XCTAssertEqual(book.shown.map(\.id), [1])
        book.add([line(3, "x", "bad", .error), line(4, "x", "fine")])
        XCTAssertEqual(book.shown.map(\.id), [3, 1], "New lines go through the filter as well")
        book.filter = .process("Kite")
        book.search = "LEVEL"
        XCTAssertEqual(book.shown.map(\.id), [2])
        XCTAssertTrue(book.text().hasSuffix("Note Kite: Level 2"))
        book.search = ""
        book.filter = .everything
        book.add((5..<7_000).map { line($0, "Kite", "x") })
        XCTAssertEqual(book.lines.count, LogBook.limit)
        XCTAssertEqual(book.lines.last?.id, 6_999)
        XCTAssertEqual(book.shown.count, LogBook.shownLimit)
        book.clear()
        XCTAssertTrue(book.shown.isEmpty && book.processes.isEmpty)
    }

    func testNamesOfPlaces() {
        XCTAssertEqual(HostName.short("lb-140-82-121-4-fra.github.com"), "github.com")
        XCTAssertEqual(HostName.short("fra16s52-in-f14.1e100.net"), "Google")
        XCTAssertEqual(HostName.short("a.b.co.uk"), "b.co.uk")
        XCTAssertEqual(HostName.short("router"), "router")
        let owners = Trackers.addresses(
            trackers: [("t.appsflyer.com", ["1.1.1.1", "2.2.2.2"]), ("an.facebook.com", ["3.3.3.3"])], ordinary: ["3.3.3.3", "2.2.2.2"]
        )
        XCTAssertEqual(owners, ["1.1.1.1": "t.appsflyer.com"], "An address that ordinary services use proves nothing")
        XCTAssertEqual(Set(Trackers.hosts).count, Trackers.hosts.count)
    }

    func testApps() async throws {
        let apps = try await Tunnel.run(InstalledApp.all)
        XCTAssertEqual(apps.map(\.name), ["Dice", "Kite", "Safari"], "Hidden parts of iOS aren’t apps")
        let kite = apps[1]
        XCTAssertTrue(kite.allowsDebugging)
        XCTAssertFalse(apps[0].allowsDebugging)
        XCTAssertEqual(kite.adNetworks, 40)
        XCTAssertEqual(kite.permissionTexts["NSCameraUsageDescription"], "For pictures")
        XCTAssertTrue(apps[2].isFromApple)
    }

    func testIcons() async throws {
        var icons: [String] = []
        for try await icon in IconFeed.icons(of: ["com.example.kite", "not.installed", "com.example.dice"]) {
            XCTAssertEqual(icon.picture.prefix(4), Data([0x89, 0x50, 0x4E, 0x47]))
            icons.append(icon.app)
        }
        XCTAssertEqual(icons, ["com.example.kite", "com.example.dice"])
    }

    // MARK: - When things go wrong

    func testALostConnectionIsReported() async throws {
        let feeds: [(String, () -> AsyncThrowingStream<Void, Error>)] = [
            ("log", { self.ignoringValues(LogFeed.batches(every: 0.05)) }),
            ("processes", { self.ignoringValues(PerformanceFeed.processes(every: 0.1)) }),
            ("traffic", { self.ignoringValues(TrafficFeed.events()) })
        ]
        for (name, feed) in feeds {
            phone.behave("ok")
            var count = 0
            do {
                for try await _ in feed() {
                    count += 1
                    if count == 3 { phone.behave("drop") }
                }
                XCTFail("The \(name) feed ended without saying why")
            } catch {
                XCTAssertTrue(error is LinkError, "\(name): \(error)")
            }
        }
    }

    func testASilentPhoneIsReported() async throws {
        LiveFeed.patience = 0.5
        defer { LiveFeed.patience = 20 }
        phone.behave("quiet")
        await expectFailure(LogFeed.batches()) { $0.errorDescription?.contains("didn’t answer") == true }
        await expectFailure(PerformanceFeed.processes(every: 0.1)) { $0.errorDescription?.contains("didn’t answer") == true }
    }

    func testAFeedThatStopsIsReported() async throws {
        LiveFeed.patience = 0.4
        defer { LiveFeed.patience = 20 }
        var count = 0
        do {
            for try await _ in PerformanceFeed.processes(every: 0.1) {
                count += 1
                if count == 8 { phone.behave("quiet") }
            }
            XCTFail("It ended without saying why")
        } catch { XCTAssertTrue("\(error)".contains("Nothing after"), "\(error)") }
        XCTAssertGreaterThanOrEqual(count, 8, "It may take longer than the limit as long as something comes")
    }

    // MARK: - The shared connection

    func testEverythingSharesOneConnection() async throws {
        SharedTunnel.patience = 0.6
        let before = Tunnel.made
        async let processes = first(5, of: PerformanceFeed.processes(every: 0.1))
        async let frames = first(5, of: PerformanceFeed.frames())
        async let apps = Tunnel.run(InstalledApp.all)
        let (loads, pictures, list) = try await (processes, frames, apps)
        XCTAssertEqual([loads.count, pictures.count, list.count], [5, 5, 3])
        // The next tool is quick enough to find it still open.
        _ = try await first(1, of: BatteryFeed.readings(every: 0.1))
        XCTAssertEqual(Tunnel.made - before, 1)
    }

    func testAConnectionThatDiedIsReplaced() async throws {
        SharedTunnel.patience = 5
        defer { SharedTunnel.shared.drop() }
        for use in ["a job", "a feed"] {
            _ = try await Tunnel.run(InstalledApp.all)
            let before = Tunnel.made
            // Nobody tells the app about it, as after a while in the background.
            try SharedTunnel.shared.use { $0.close() }
            if use == "a job" {
                let apps = try await Tunnel.run(InstalledApp.all)
                XCTAssertEqual(apps.count, 3)
            } else { _ = try await first(2, of: PerformanceFeed.processes(every: 0.1)) }
            XCTAssertEqual(Tunnel.made - before, 1, use)
        }
    }

    func testARefusalIsNoReasonToConnectAgain() async throws {
        SharedTunnel.patience = 1
        let before = Tunnel.made
        let processes = Task { try await first(12, of: PerformanceFeed.processes(every: 0.1)) }
        try await Task.sleep(for: .milliseconds(300))
        phone.behave("deny")
        await expectFailure(BatteryFeed.readings(every: 0.1)) { $0.errorDescription?.contains("read the battery") == true }
        let samples = try await processes.value
        XCTAssertEqual(samples.count, 12, "Another tool lost its connection")
        XCTAssertEqual(Tunnel.made - before, 1)
    }

    func testBeingTurnedAway() async throws {
        Tunnel.refuse(2)
        let apps = try await Tunnel.run(InstalledApp.all)
        XCTAssertEqual(apps.count, 3)
        try await Task.sleep(for: .milliseconds(300))
        Tunnel.refuse(3)
        do {
            _ = try await Tunnel.run(InstalledApp.all)
            XCTFail("It worked")
        } catch { XCTAssertEqual((error as? LinkError)?.detail, "Connection reset by peer") }
    }

    /// The ones that waited for a connection share its failure, instead of waiting for one of their own each.
    func testEveryoneLearnsThatItFailed() async throws {
        Tunnel.pauses = [0.2, 0.2]
        Tunnel.refuse(3)
        let lock = NSLock()
        var failures = 0
        // Threads of their own, because a small computer would otherwise start some too late.
        for _ in 0..<4 {
            Thread.detachNewThread {
                let worked = (try? SharedTunnel.shared.use(InstalledApp.all)) != nil
                lock.withLock { failures += worked ? 0 : 1 }
            }
        }
        for _ in 0..<40 where lock.withLock({ failures }) < 4 { try await Task.sleep(for: .milliseconds(25)) }
        XCTAssertEqual(lock.withLock { failures }, 4)
        let apps = try await Tunnel.run(InstalledApp.all)
        XCTAssertEqual(apps.count, 3)
    }

    func testInTheBackground() async throws {
        SharedTunnel.patience = 60
        defer { SharedTunnel.shared.setInBackground(false) }
        _ = try await Tunnel.run(InstalledApp.all)
        XCTAssertEqual(Tunnel.alive, 1)
        SharedTunnel.shared.setInBackground(true)
        XCTAssertEqual(Tunnel.alive, 0, "It would be dead when the app comes back")
        // Something that goes on in the background keeps it for as long as it needs it.
        _ = try await first(3, of: PerformanceFeed.frames())
        for _ in 0..<40 where Tunnel.alive > 0 { try await Task.sleep(for: .milliseconds(25)) }
        XCTAssertEqual(Tunnel.alive, 0)
    }

    /// The reading thread is stuck waiting for a value that never comes. Leaving has to free it.
    func testLeavingWakesAStuckFeed() async throws {
        for _ in 0..<5 {
            phone.behave("ok")
            let reader = Task {
                for try await _ in LogFeed.batches(every: 0.02) { self.phone.behave("quiet") }
            }
            try await Task.sleep(for: .seconds(0.6))
            XCTAssertGreaterThan(Tunnel.alive, 0)
            reader.cancel()
            _ = await reader.result
            for _ in 0..<60 where Tunnel.alive > 0 { try await Task.sleep(for: .milliseconds(25)) }
            XCTAssertEqual(Tunnel.alive, 0, "The feed is still waiting")
        }
    }

    func testOpeningAndClosingQuickly() async throws {
        for delay in [0, 1, 5, 20, 60, 150] {
            let reader = Task { for try await _ in PerformanceFeed.processes(every: 0.1) {} }
            try await Task.sleep(for: .milliseconds(delay))
            reader.cancel()
            _ = await reader.result
        }
    }

    // MARK: - Helpers

    private func first<Value>(_ count: Int, of feed: AsyncThrowingStream<Value, Error>) async throws -> [Value] {
        var values: [Value] = []
        for try await value in feed {
            values.append(value)
            if values.count == count { break }
        }
        XCTAssertEqual(values.count, count, "The feed ended early")
        return values
    }

    private func ignoringValues<Value>(_ feed: AsyncThrowingStream<Value, Error>) -> AsyncThrowingStream<Void, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    for try await _ in feed { continuation.yield() }
                    continuation.finish()
                } catch { continuation.finish(throwing: error) }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func expectFailure<Value>(_ feed: AsyncThrowingStream<Value, Error>, _ isExpected: (LinkError) -> Bool) async {
        do {
            for try await _ in feed { return XCTFail("It worked") }
            XCTFail("It ended without saying why")
        } catch {
            XCTAssertTrue((error as? LinkError).map(isExpected) ?? false, "\(error)")
        }
    }
}
