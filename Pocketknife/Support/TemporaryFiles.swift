import Foundation

enum TemporaryFiles {
    /// Copies that were being cleaned, saved or shared when the app was last closed. Nobody needs them anymore, and videos are big.
    /// Call it at launch. Only what is there at that moment goes, because new ones can come while it is still busy.
    @discardableResult
    static func removeLeftovers() -> Task<Void, Never> {
        let all = (try? FileManager.default.contentsOfDirectory(at: .temporaryDirectory, includingPropertiesForKeys: nil)) ?? []
        let leftovers = all.filter { isOurs($0.lastPathComponent) }
        return Task.detached(priority: .utility) { for file in leftovers { try? FileManager.default.removeItem(at: file) } }
    }

    /// Parts of iOS keep things in the same folder.
    private static func isOurs(_ name: String) -> Bool {
        UUID(uuidString: name) != nil || name == "Pocketknife.pcap" || name == "checkup.caf" || name.hasPrefix("CFNetworkDownload_")
    }
}
