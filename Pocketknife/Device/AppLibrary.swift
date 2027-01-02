import Foundation

/// The apps on this iPhone. Listing them takes a moment, so the tools share one list.
@MainActor
final class AppLibrary: ObservableObject {
    static let shared = AppLibrary()

    @Published private(set) var apps: [InstalledApp] = []
    private var listing: Task<[InstalledApp], Error>?

    private init() {}

    /// Lists them again when `fresh` is set, and reuses the last list otherwise.
    @discardableResult
    func load(fresh: Bool = false) async throws -> [InstalledApp] {
        if let listing { return try await listing.value }
        if !fresh, !apps.isEmpty { return apps }
        let task = Task {
            try await Connection.shared.requireReady()
            return try await Self.list()
        }
        listing = task
        defer { listing = nil }
        apps = try await task.value
        return apps
    }

    /// For showing "Safari" instead of "MobileSafari" or "com.apple.mobilesafari". Empty when the list can't be read.
    func namesByExecutable() async -> [String: String] {
        let apps = (try? await load()) ?? []
        return Dictionary(apps.flatMap { [($0.executable, $0.name), ($0.id, $0.name)] }, uniquingKeysWith: { first, _ in first })
    }

    private static func list() async throws -> [InstalledApp] {
        #if targetEnvironment(simulator)
        return SimulatedPhone.apps
        #else
        return try await Tunnel.run(InstalledApp.all)
        #endif
    }
}
