import Foundation
import idevice

/// Converts between the library's property lists and Swift values.
enum Plist {
    /// Takes the list over and frees it.
    static func take(_ node: plist_t?) -> Any? {
        guard let node else { return nil }
        defer { plist_free(node) }
        var bytes: UnsafeMutablePointer<CChar>?
        var length: UInt32 = 0
        guard plist_to_bin(node, &bytes, &length) == PLIST_ERR_SUCCESS, let bytes, length > 0 else { return nil }
        defer { plist_mem_free(bytes) }
        return try? PropertyListSerialization.propertyList(from: Data(bytes: bytes, count: Int(length)), format: nil)
    }

    /// Lends the value to `body` in the library's own form.
    static func lend<Result>(_ value: Any, to body: (plist_t) throws -> Result) throws -> Result {
        let data = try PropertyListSerialization.data(fromPropertyList: value, format: .binary, options: 0)
        var node: plist_t?
        data.withUnsafeBytes { bytes in
            _ = plist_from_bin(bytes.bindMemory(to: CChar.self).baseAddress, UInt32(data.count), &node)
        }
        guard let node else { throw CocoaError(.propertyListReadCorrupt) }
        defer { plist_free(node) }
        return try body(node)
    }
}
