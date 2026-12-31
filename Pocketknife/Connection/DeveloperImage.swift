import Foundation
import idevice

/// Apple's developer files. iOS only offers its location service once they are in place,
/// and they have to be put back after every restart.
/// Based on StikDebug's DeveloperDiskImageService and mounting code (AGPL-3.0).
enum DeveloperImage {
    /// iOS 26.4 moved these files to a new format, called a cryptex.
    private static var usesCryptex: Bool {
        if #available(iOS 26.4, *) { return true }
        return false
    }

    private static var folderName: String {
        usesCryptex ? "Xcode_iOS_DDI_Cryptex" : "Xcode_iOS_DDI_Personalized"
    }

    private static var fileNames: [String] {
        let common = ["BuildManifest.plist", "Image.dmg", "Image.dmg.trustcache"]
        return usesCryptex ? common + ["Image.dmg.cryptex_info", "Image.dmg.root_hash"] : common
    }

    private static var folder: URL {
        URL.applicationSupportDirectory.appending(path: "DeveloperImage/\(folderName)", directoryHint: .isDirectory)
    }

    static func downloadIfNeeded() async throws {
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        for name in fileNames {
            let destination = folder.appending(path: name)
            guard !files.fileExists(atPath: destination.path) else { continue }
            let source = URL(string: "https://raw.githubusercontent.com/doronz88/DeveloperDiskImage/main/PersonalizedImages/\(folderName)/\(name)")!
            let (temporary, response) = try await URLSession.shared.download(from: source)
            defer { try? files.removeItem(at: temporary) }
            guard let status = (response as? HTTPURLResponse)?.statusCode, 200..<300 ~= status else {
                throw LinkError(.developerImage, detail: "Download of \(name) failed")
            }
            try files.moveItem(at: temporary, to: destination)
        }
    }

    // MARK: - Blocking calls, for the connection queue

    static func isInstalled(over tunnel: Tunnel) throws -> Bool {
        if usesCryptex {
            var installed: UnsafeMutablePointer<InstalledCryptexC>?
            defer { cryptexd_free_installed_cryptex(installed) }
            if let error = cryptexd_installed_ddi(tunnel.adapter, tunnel.handshake, &installed) {
                idevice_error_free(error)
            } else {
                return installed != nil
            }
        }
        return try withImageMounter(over: tunnel) { mounter in
            var devices: UnsafeMutablePointer<plist_t?>?
            var count = 0
            if let error = image_mounter_copy_devices(mounter, &devices, &count) {
                let error = LinkError(.developerImage, consuming: error)
                // iOS answers with one of these two codes when nothing is mounted.
                if error.code == 14 || error.code == 29 { return false }
                throw error
            }
            if let devices {
                for index in 0..<count {
                    if let device = devices[index] { plist_free(device) }
                }
                idevice_data_free(
                    UnsafeMutableRawPointer(devices).assumingMemoryBound(to: UInt8.self),
                    UInt(count * MemoryLayout<plist_t?>.stride)
                )
            }
            return count > 0
        }
    }

    static func install(over tunnel: Tunnel) throws {
        if usesCryptex {
            try installCryptex(over: tunnel)
        } else {
            try mountPersonalized(over: tunnel)
        }
    }

    private static func installCryptex(over tunnel: Tunnel) throws {
        var assets: OpaquePointer?
        if let error = folder.path.withCString({ cryptex1_assets_load($0, &assets) }) {
            throw LinkError(.developerImage, consuming: error)
        }
        guard let assets else { throw LinkError(.developerImage, detail: "Files didn’t load") }
        defer { cryptex1_assets_free(assets) }
        if let error = cryptexd_install_ddi(tunnel.adapter, tunnel.handshake, assets, nil) {
            throw LinkError(.developerImage, consuming: error)
        }
    }

    private static func mountPersonalized(over tunnel: Tunnel) throws {
        let image = try Data(contentsOf: folder.appending(path: "Image.dmg"), options: .mappedIfSafe)
        let trustCache = try Data(contentsOf: folder.appending(path: "Image.dmg.trustcache"))
        let manifest = try Data(contentsOf: folder.appending(path: "BuildManifest.plist"))
        let chip = try chipID(over: tunnel)

        try withImageMounter(over: tunnel) { mounter in
            let error = image.withUnsafeBytes { image in
                trustCache.withUnsafeBytes { trustCache in
                    manifest.withUnsafeBytes { manifest in
                        image_mounter_mount_personalized_rsd(
                            mounter, tunnel.adapter, tunnel.handshake,
                            image.bindMemory(to: UInt8.self).baseAddress, image.count,
                            trustCache.bindMemory(to: UInt8.self).baseAddress, trustCache.count,
                            manifest.bindMemory(to: UInt8.self).baseAddress, manifest.count,
                            nil, chip
                        )
                    }
                }
            }
            if let error { throw LinkError(.developerImage, consuming: error) }
        }
    }

    private static func chipID(over tunnel: Tunnel) throws -> UInt64 {
        var client: OpaquePointer?
        if let error = lockdownd_connect_rsd(tunnel.adapter, tunnel.handshake, &client) {
            throw LinkError(.developerImage, consuming: error)
        }
        guard let client else { throw LinkError(.developerImage, detail: "No lockdown client") }
        defer { lockdownd_client_free(client) }

        var value: plist_t?
        if let error = lockdownd_get_value(client, "UniqueChipID", nil, &value) {
            throw LinkError(.developerImage, consuming: error)
        }
        guard let value else { throw LinkError(.developerImage, detail: "No chip ID") }
        defer { plist_free(value) }
        var chip: UInt64 = 0
        plist_get_uint_val(value, &chip)
        guard chip != 0 else { throw LinkError(.developerImage, detail: "No chip ID") }
        return chip
    }

    private static func withImageMounter<Result>(
        over tunnel: Tunnel, _ body: (OpaquePointer) throws -> Result
    ) throws -> Result {
        var mounter: OpaquePointer?
        if let error = image_mounter_connect_rsd(tunnel.adapter, tunnel.handshake, &mounter) {
            throw LinkError(.developerImage, consuming: error)
        }
        guard let mounter else { throw LinkError(.developerImage, detail: "No image mounter") }
        defer { image_mounter_free(mounter) }
        return try body(mounter)
    }
}
