#if targetEnvironment(simulator)
import UIKit

/// The library only exists for real iPhones. With `-simulatedPhone YES` the Simulator makes the readings up
/// instead, so that every page can be used and tested. None of this is part of the app people install.
enum SimulatedPhone {
    static let isOn = UserDefaults.standard.bool(forKey: "simulatedPhone")

    static func feed<Value>(every seconds: Double, _ value: @escaping (Int) -> Value) -> AsyncThrowingStream<Value, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                var turn = 0
                while !Task.isCancelled {
                    continuation.yield(value(turn))
                    turn += 1
                    try? await Task.sleep(for: .seconds(seconds))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    static func battery(_ turn: Int) -> BatteryReading {
        BatteryReading(registry: [
            "CurrentCapacity": 82, "IsCharging": true, "ExternalConnected": true, "NominalChargeCapacity": 4_498,
            "DesignCapacity": 4_685, "CycleCount": 214, "Temperature": 3_120, "Voltage": 4_020, "InstantAmperage": 4_450 + turn % 5 * 20,
            "AdapterDetails": ["Watts": 20], "Serial": "F5D000000000"
        ])!
    }

    static let facts = DeviceFacts(values: [
        "ModelNumber": "MYW33", "RegionInfo": "LL/A", "HardwareModel": "D94AP", "BuildVersion": "24A346", "SerialNumber": "TEST00000000",
        "FirmwareVersion": "iBoot-13822.1.2", "BasebandVersion": "3.00.00", "WiFiAddress": "00:00:5e:00:53:01",
        "BluetoothAddress": "00:00:5e:00:53:02", "ActivationState": "Activated"
    ])

    static func processes(_ turn: Int) -> [ProcessLoad] {
        [
            ProcessLoad(id: 310, name: "MobileSafari", processor: 84 + Double(turn % 4) * 6, memory: 412_000_000),
            ProcessLoad(id: 420, name: "Kite", processor: 54, memory: 1_500_000_000),
            ProcessLoad(id: 60, name: "SpringBoard", processor: 24, memory: 90_000_000),
            ProcessLoad(id: 41, name: "locationd", processor: 0.5, memory: 9_000_000)
        ]
    }

    static func log(_ turn: Int) -> [LogLine] {
        let texts: [(String, LogLine.Level, String)] = [
            ("Kite", .normal, "Loaded level \(turn)"), ("locationd", .error, "Couldn’t get a fix in time"),
            ("SpringBoard", .normal, "Icon layout saved"), ("MobileSafari", .debug, "Page finished loading after 412 ms")
        ]
        let (process, level, text) = texts[turn % texts.count]
        return [LogLine(id: turn, time: .now, process: process, level: level, text: text, subsystem: nil)]
    }

    static func traffic(_ turn: Int) -> [TrafficEvent] {
        guard turn > 0 else {
            return [
                .opened(connection: 1, process: 420, address: "192.0.2.10", port: 443),
                .opened(connection: 2, process: 420, address: "192.0.2.11", port: 443),
                .opened(connection: 3, process: 310, address: "198.51.100.7", port: 443)
            ]
        }
        return [
            .moved(connection: 1, received: UInt64(turn) * 41_000, sent: 900), .moved(connection: 2, received: UInt64(turn) * 2_000, sent: 100),
            .moved(connection: 3, received: UInt64(turn) * 9_000, sent: 500)
        ]
    }

    static func capture(to file: URL) -> AsyncThrowingStream<CaptureState, Error> {
        try? Data(CaptureFile.head).write(to: file)
        return feed(every: 0.3) { turn in
            CaptureState(packets: turn * 41, bytes: UInt64(turn) * 82_000, rows: turn == 0 ? [] : [
                .init(process: "Kite", host: "ads.example.com", port: 443, kind: "TLS", bytes: UInt64(turn) * 52_000),
                .init(process: "MobileSafari", host: "www.example.org", port: 443, kind: "QUIC", bytes: UInt64(turn) * 29_000),
                .init(process: "mDNSResponder", host: "192.0.2.53", port: 53, kind: "DNS", bytes: UInt64(turn) * 1_000)
            ])
        }
    }

    static let layout: HomeLayout = {
        func app(_ name: String) -> [String: Any] { ["displayIdentifier": "com.example.\(name)", "bundleIdentifier": "com.example.\(name)", "displayName": name] }
        let folder: [String: Any] = ["displayName": "Games", "listType": "folder", "iconLists": [[app("dice"), app("orbit")]]]
        let pages: [[Any]] = [[app("quill")], [["gridSize": "medium", "elementType": "widget"], app("kite"), app("harbor"), folder, app("fernly")], [app("kite2"), app("harbor2")]]
        return HomeLayout(pages)!
    }()

    // MARK: - Media saver

    static func media(at link: MediaLink) async throws -> FoundMedia {
        try await Task.sleep(for: .milliseconds(600))
        if link.site == .instagram { throw SaverError.needsLogin("Instagram") }
        func source(_ size: Int64) -> MediaSource { MediaSource(url: link.url, size: size) }
        guard link.site == .youtube else {
            return FoundMedia(site: link.site, title: "A picture of a hill", author: link.url.host(), pieces: [[MediaChoice(title: "Picture", kind: .picture, main: source(90_000))]])
        }
        return FoundMedia(site: .youtube, title: "A day at the zoo", author: "Someone", pieces: [[
            MediaChoice(title: "1080p", kind: .video, main: source(48_000_000), sound: source(2_000_000)), MediaChoice(title: "720p", kind: .video, main: source(21_000_000), sound: source(2_000_000)),
            MediaChoice(title: "Audio only", kind: .sound, main: source(2_000_000))
        ]])
    }

    static func download(_ choice: MediaChoice, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        for step in 1...5 { try await Task.sleep(for: .milliseconds(150)); progress(Double(step) / 5) }
        let file = URL.temporaryDirectory.appending(path: choice.kind == .sound ? "A day at the zoo.m4a" : "A picture of a hill.png")
        try icon(of: "com.example.hill").write(to: file)
        return file
    }

    static func instagram(_ path: String) -> Loose {
        func user(_ id: Int, _ name: String) -> [String: Any] { ["pk": id, "username": name, "profile_pic_url": "https://example.com/\(id).jpg"] }
        guard let id = path.split(separator: "=").last.map(String.init), path.contains("reels_media") else {
            return Loose(["tray": [["user": user(1, "liv.makes"), "latest_reel_media": 20, "seen": 0], ["user": user(2, "the.trail"), "latest_reel_media": 20, "seen": 20]]])
        }
        let items = (1...2).map { ["id": "\(id)_\($0)", "taken_at": Date.now.timeIntervalSince1970 - 7_200, "image_versions2": ["candidates": [["url": "https://example.com/\($0).jpg", "width": 1080, "height": 1920]]]] as [String: Any] }
        return Loose(["reels": [id: ["items": items]]])
    }

    static let devices = [
        NetworkDevice(address: "192.168.1.1", name: "Router", kind: .router), NetworkDevice(address: "192.168.1.24", name: "This iPhone", kind: .thisPhone),
        NetworkDevice(address: "192.168.1.31", name: "Living room TV", kind: .tv), NetworkDevice(address: "192.168.1.40", name: "Printer", kind: .printer),
        NetworkDevice(address: "192.168.1.57", name: "Unknown device", kind: .unknown)
    ]

    static let processes = [420: "Kite", 310: "MobileSafari"]

    static let apps: [InstalledApp] = [
        ("com.example.kite", "Kite", true), ("com.example.dice", "Dice", false), ("com.example.quill", "Quill", false),
        ("com.example.harbor", "Harbor", true), ("com.example.fernly", "Fernly", false), ("com.example.orbit", "Orbit", false)
    ].compactMap { id, name, allowsDebugging in
        InstalledApp([
            "CFBundleIdentifier": id, "CFBundleDisplayName": name, "CFBundleExecutable": name, "ApplicationType": "User",
            "CFBundleShortVersionString": "1.2", "Entitlements": ["get-task-allow": allowsDebugging],
            "NSCameraUsageDescription": "To take pictures", "NSLocationWhenInUseUsageDescription": "For the weather",
            "SKAdNetworkItems": Array(repeating: 0, count: name == "Kite" ? 40 : 0)
        ])
    } + [InstalledApp([
        "CFBundleIdentifier": "com.apple.mobilesafari", "CFBundleDisplayName": "Safari", "CFBundleExecutable": "MobileSafari", "ApplicationType": "System"
    ])!]

    static func icons(of apps: [String]) -> AsyncThrowingStream<(app: String, picture: Data), Error> {
        AsyncThrowingStream { continuation in
            for app in apps { continuation.yield((app, icon(of: app))) }
            continuation.finish()
        }
    }

    /// A plain square with the first letter of the app.
    static func icon(of app: String) -> Data {
        let letter = app.split(separator: ".").last?.first.map { String($0).uppercased() } ?? "?"
        let size = CGSize(width: 120, height: 120)
        return UIGraphicsImageRenderer(size: size).pngData { context in
            UIColor(hue: CGFloat(abs(app.hashValue) % 100) / 100, saturation: 0.55, brightness: 0.7, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            (letter as NSString).draw(at: CGPoint(x: 36, y: 22), withAttributes: [
                .font: UIFont.systemFont(ofSize: 60, weight: .bold), .foregroundColor: UIColor.white
            ])
        }
    }
}
#endif
