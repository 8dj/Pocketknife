import Foundation

/// A zip file taken apart, so that some of its files can be replaced. Everything else stays as it was,
/// still compressed.
struct ZipArchive {
    struct Entry {
        let name: String
        fileprivate let rawName: Data
        fileprivate var flags: UInt16
        fileprivate(set) var method: UInt16
        fileprivate var checksum: UInt32
        fileprivate var size: Int
        fileprivate(set) var packed: Data
        fileprivate let attributes: UInt32

        /// The file itself. Nil when it is packed in a way that isn't understood.
        var content: Data? {
            if method == 0 { return packed }
            #if canImport(Compression)
            if method == 8 { return size == 0 ? Data() : try? (packed as NSData).decompressed(using: .zlib) as Data }
            #endif
            return nil
        }

        mutating func replace(with content: Data) {
            packed = content
            method = 0
            size = content.count
            checksum = ZipArchive.checksum(of: content)
        }
    }

    var entries: [Entry] = []

    init(_ data: Data) throws {
        let bytes = Bytes(data)
        guard let end = bytes.endRecord() else { throw CleaningError.unreadable }
        let count = Int(try bytes.short(end + 10))
        var place = Int(try bytes.long(end + 16))
        for _ in 0..<count {
            guard try bytes.long(place) == 0x0201_4B50 else { throw CleaningError.unreadable }
            let flags = try bytes.short(place + 8)
            let packedSize = try bytes.long(place + 20), size = try bytes.long(place + 24), local = try bytes.long(place + 42)
            let nameLength = Int(try bytes.short(place + 28))
            let extraLength = Int(try bytes.short(place + 30)), commentLength = Int(try bytes.short(place + 32))
            // Locked files, and sizes that need the bigger zip format.
            guard flags & 1 == 0, packedSize != .max, size != .max, local != .max else { throw CleaningError.unreadable }
            let rawName = try bytes.part(place + 46, nameLength)
            guard try bytes.long(Int(local)) == 0x0403_4B50 else { throw CleaningError.unreadable }
            let start = Int(local) + 30 + Int(try bytes.short(Int(local) + 26)) + Int(try bytes.short(Int(local) + 28))
            entries.append(Entry(
                name: String(decoding: rawName, as: UTF8.self), rawName: rawName, flags: flags,
                method: try bytes.short(place + 10), checksum: try bytes.long(place + 16), size: Int(size),
                packed: try bytes.part(start, Int(packedSize)), attributes: try bytes.long(place + 38)
            ))
            place += 46 + nameLength + extraLength + commentLength
        }
    }

    /// A new one, with nothing compressed.
    init(files: [(name: String, content: Data)]) {
        entries = files.map { file in
            // Bit 11 says that the names are UTF-8.
            Entry(
                name: file.name, rawName: Data(file.name.utf8), flags: 1 << 11, method: 0, checksum: Self.checksum(of: file.content),
                size: file.content.count, packed: file.content, attributes: 0
            )
        }
    }

    /// Writes it out again, without the times at which the files were changed.
    func data() -> Data {
        var output = Writer(), list = Writer()
        for entry in entries {
            let offset = output.data.count
            output.long(0x0403_4B50)
            describe(entry, in: &output)
            output.data += entry.rawName
            output.data += entry.packed

            list.long(0x0201_4B50)
            list.short(20)
            describe(entry, in: &list)
            for _ in 0..<3 { list.short(0) } // No comment, first disk, no kind.
            list.long(entry.attributes)
            list.long(UInt32(offset))
            list.data += entry.rawName
        }
        let start = output.data.count
        output.data += list.data
        output.long(0x0605_4B50)
        output.long(0)
        output.short(UInt16(entries.count))
        output.short(UInt16(entries.count))
        output.long(UInt32(list.data.count))
        output.long(UInt32(start))
        output.short(0)
        return output.data
    }

    /// The part that stands both in front of a file and in the list at the end.
    private func describe(_ entry: Entry, in writer: inout Writer) {
        writer.short(20)
        // Bit 3 promises the sizes after the file. They are known here, so they come first.
        writer.short(entry.flags & ~8)
        writer.short(entry.method)
        // 1 January 1980, the earliest date a zip file knows.
        writer.short(0)
        writer.short(0x21)
        writer.long(entry.checksum)
        writer.long(UInt32(entry.packed.count))
        writer.long(UInt32(entry.size))
        writer.short(UInt16(entry.rawName.count))
        writer.short(0)
    }

    private struct Writer {
        var data = Data()

        mutating func short(_ value: UInt16) {
            data.append(UInt8(value & 0xFF))
            data.append(UInt8(value >> 8))
        }

        mutating func long(_ value: UInt32) {
            short(UInt16(value & 0xFFFF))
            short(UInt16(value >> 16))
        }
    }

    static func checksum(of data: Data) -> UInt32 {
        var sum = ~UInt32(0)
        for byte in data { sum = table[Int((sum ^ UInt32(byte)) & 0xFF)] ^ (sum >> 8) }
        return ~sum
    }

    private static let table: [UInt32] = (0..<256).map { index in
        (0..<8).reduce(UInt32(index)) { value, _ in value & 1 == 1 ? 0xEDB8_8320 ^ (value >> 1) : value >> 1 }
    }

    /// Reads numbers out of a file that may be cut off or made up.
    private struct Bytes {
        let data: Data
        init(_ data: Data) { self.data = Data(data) }

        func part(_ start: Int, _ length: Int) throws -> Data {
            guard start >= 0, length >= 0, start <= data.count, length <= data.count - start else { throw CleaningError.unreadable }
            return data.subdata(in: start..<start + length)
        }

        func short(_ place: Int) throws -> UInt16 {
            let part = try part(place, 2)
            return UInt16(part[0]) | UInt16(part[1]) << 8
        }

        func long(_ place: Int) throws -> UInt32 { UInt32(try short(place)) | UInt32(try short(place + 2)) << 16 }

        /// The list of files is announced at the very end, before an optional comment.
        func endRecord() -> Int? {
            guard data.count >= 22 else { return nil }
            return stride(from: data.count - 22, through: max(0, data.count - 22 - 65_535), by: -1)
                .first { (try? long($0)) == 0x0605_4B50 }
        }
    }
}
