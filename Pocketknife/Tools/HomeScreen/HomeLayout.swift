import Foundation
import idevice

/// Where every app, folder and widget on the Home Screen is, the way iOS keeps it.
struct HomeLayout {
    /// The dock comes first, and then every page.
    let lists: [[Any]]

    init?(_ plist: Any?) {
        guard let lists = plist as? [[Any]], !lists.isEmpty else { return nil }
        self.lists = lists
    }

    private init(lists: [[Any]]) { self.lists = lists }

    var pages: Int { lists.count - 1 }

    // MARK: - Looking at it

    enum Item: Equatable {
        case app(String)
        case folder(name: String, apps: [String])
        /// Small, medium or large.
        case widget(String)
        case other
    }

    static func item(_ entry: Any) -> Item {
        guard let entry = entry as? [String: Any] else { return (entry as? String).map(Item.app) ?? .other }
        if let inside = entry["iconLists"] as? [[Any]] {
            return .folder(name: entry["displayName"] as? String ?? "", apps: inside.flatMap { $0 }.compactMap(app))
        }
        if let size = entry["gridSize"] as? String { return .widget(size) }
        return app(entry).map(Item.app) ?? .other
    }

    private static func app(_ entry: Any) -> String? {
        guard let entry = entry as? [String: Any] else { return entry as? String }
        guard entry["iconLists"] == nil, entry["gridSize"] == nil else { return nil }
        return entry["bundleIdentifier"] as? String ?? entry["displayIdentifier"] as? String
    }

    /// Every app with the way to it: page and place, and the same again inside a folder.
    private var places: [String: [Int]] {
        var places: [String: [Int]] = [:]
        for (page, list) in lists.enumerated() {
            for (place, entry) in list.enumerated() {
                if let app = Self.app(entry) { places[app] = [page, place] }
                for (inner, apps) in ((entry as? [String: Any])?["iconLists"] as? [[Any]] ?? []).enumerated() {
                    for (spot, entry) in apps.enumerated() { if let app = Self.app(entry) { places[app] = [page, place, inner, spot] } }
                }
            }
        }
        return places
    }

    var apps: Set<String> { Set(places.keys) }

    /// How many apps are somewhere else there, or only here.
    func differences(to other: HomeLayout) -> Int {
        let here = places, there = other.places
        return here.filter { there[$0.key] != $0.value }.count
    }

    // MARK: - Putting it back

    /// The same for the iPhone as it is now: without apps that are gone, and with newer ones on a page at the end.
    func adapted(to current: HomeLayout, installed: Set<String>) -> HomeLayout {
        let present = installed.union(current.apps)
        func kept(_ entries: [Any]) -> [Any] {
            entries.compactMap { entry in
                if let app = Self.app(entry) { return present.contains(app) ? entry : nil }
                guard var folder = entry as? [String: Any], let inside = folder["iconLists"] as? [[Any]] else { return entry }
                let left = inside.map(kept).filter { !$0.isEmpty }
                guard !left.isEmpty else { return nil }
                folder["iconLists"] = left
                return folder
            }
        }
        var lists = self.lists.enumerated().map { (kept($1), $0) }.filter { !$0.0.isEmpty || $0.1 == 0 }.map(\.0)
        let known = apps
        var new: [Any] = []
        for entry in current.lists.flatMap({ $0 }) {
            if let app = Self.app(entry) { if !known.contains(app) { new.append(entry) } }
            for entry in ((entry as? [String: Any])?["iconLists"] as? [[Any]] ?? []).flatMap({ $0 }) {
                if let app = Self.app(entry), !known.contains(app) { new.append(entry) }
            }
        }
        for start in stride(from: 0, to: new.count, by: 24) { lists.append(Array(new[start..<min(start + 24, new.count)])) }
        return HomeLayout(lists: lists)
    }

    // MARK: - From and to the iPhone

    private static let version = "2"

    static func read(over tunnel: Tunnel) throws -> HomeLayout {
        let step = LinkError.Step.service("read your Home Screen")
        return try tunnel.with(step, open: springboard_services_connect_rsd, close: springboard_services_free) { client in
            var node: plist_t?
            try LinkError.check(step, springboard_services_get_icon_state(client, version, &node))
            guard let layout = HomeLayout(Plist.take(node)) else { throw LinkError(step, detail: "Not a layout") }
            return layout
        }
    }

    private func write(over tunnel: Tunnel) throws {
        let step = LinkError.Step.service("change your Home Screen")
        try tunnel.with(step, open: springboard_services_connect_rsd, close: springboard_services_free) { client in
            try Plist.lend(lists) { try LinkError.check(step, springboard_services_set_icon_state(client, $0, Self.version)) }
            // The iPhone says nothing back. Asking for something else makes sure that it got this far.
            var node: plist_t?
            try LinkError.check(step, springboard_services_get_icon_state(client, Self.version, &node))
            _ = Plist.take(node)
        }
    }

    /// Returns how many apps ended up somewhere else, because iOS has the last word.
    func restore(installed: Set<String>, over tunnel: Tunnel, patience: Int = 10) throws -> Int {
        let wanted = adapted(to: try Self.read(over: tunnel), installed: installed)
        try wanted.write(over: tunnel)
        var left = 0
        for _ in 0..<patience {
            left = wanted.differences(to: try Self.read(over: tunnel))
            if left == 0 { break }
            Thread.sleep(forTimeInterval: 0.4)
        }
        return left
    }
}
