import Foundation
import idevice

/// An app on this iPhone, as iOS describes it.
struct InstalledApp: Identifiable, Hashable {
    let id: String
    let name: String
    let executable: String
    let version: String?
    let isFromApple: Bool
    /// Signed so that a debugger may attach, which JIT and RAM boost need.
    let allowsDebugging: Bool
    /// The sentences the app shows when it asks for something, by their Info.plist key.
    let permissionTexts: [String: String]
    let backgroundModes: [String]
    /// How many ad networks it is set up to report installs to.
    let adNetworks: Int

    static let attributes = [
        "CFBundleIdentifier", "CFBundleDisplayName", "CFBundleName", "CFBundleExecutable", "CFBundleShortVersionString",
        "ApplicationType", "SBAppTags", "Entitlements", "UIBackgroundModes", "SKAdNetworkItems"
    ] + Permission.allKeys

    /// Nil for parts of iOS that have no icon on the Home Screen.
    init?(_ info: [String: Any]) {
        guard let id = info["CFBundleIdentifier"] as? String, !id.isEmpty else { return nil }
        let kind = info["ApplicationType"] as? String ?? "User"
        let tags = info["SBAppTags"] as? [String] ?? []
        guard kind == "User" || kind == "System", !tags.contains("hidden") else { return nil }
        self.id = id
        let names = [info["CFBundleDisplayName"], info["CFBundleName"], info["CFBundleExecutable"]]
        name = names.lazy.compactMap { $0 as? String }.first { !$0.isEmpty } ?? id
        executable = info["CFBundleExecutable"] as? String ?? ""
        version = info["CFBundleShortVersionString"] as? String
        isFromApple = kind == "System"
        let rights = info["Entitlements"] as? [String: Any] ?? [:]
        allowsDebugging = (rights["get-task-allow"] as? NSNumber)?.boolValue ?? (rights["get-task-allow"] as? Bool) ?? false
        permissionTexts = Dictionary(uniqueKeysWithValues: Permission.allKeys.compactMap { key in
            (info[key] as? String).map { (key, $0) }
        })
        backgroundModes = info["UIBackgroundModes"] as? [String] ?? []
        adNetworks = (info["SKAdNetworkItems"] as? [Any])?.count ?? 0
    }

    /// Every app, sorted by name.
    static func all(over tunnel: Tunnel) throws -> [InstalledApp] {
        let step = LinkError.Step.service("list your apps")
        return try tunnel.with(step, open: installation_proxy_connect_rsd, close: installation_proxy_client_free) { client in
            try Plist.lend(["ApplicationType": "Any", "ReturnAttributes": attributes]) { options in
                var list: UnsafeMutablePointer<plist_t?>?
                var count = 0
                try LinkError.check(step, installation_proxy_browse(client, options, &list, &count))
                guard let list else { return [] }
                defer {
                    idevice_data_free(
                        UnsafeMutableRawPointer(list).assumingMemoryBound(to: UInt8.self),
                        UInt(count * MemoryLayout<plist_t?>.stride)
                    )
                }
                return (0..<count)
                    .compactMap { (Plist.take(list[$0]) as? [String: Any]).flatMap(InstalledApp.init) }
                    .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            }
        }
    }
}
