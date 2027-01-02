import Foundation

/// How certificates and signatures are written down: every value has its kind and its length in front of it,
/// and many values hold more of the same.
enum DER {
    struct Value {
        let kind: UInt8
        let content: Data
        /// With kind and length, exactly as it stood there.
        let whole: Data

        var parts: [Value]? { DER.values(in: content) }
    }

    enum Kind {
        static let number: UInt8 = 0x02, bits: UInt8 = 0x03, bytes: UInt8 = 0x04, nothing: UInt8 = 0x05, name: UInt8 = 0x06
        static let text: UInt8 = 0x0C, date: UInt8 = 0x17, longDate: UInt8 = 0x18, list: UInt8 = 0x30, set: UInt8 = 0x31
        /// The first of the values that only mean something where they are.
        static let first: UInt8 = 0xA0
    }

    /// Nil when it is cut off or written in another way. Files can hold anything, so nothing here is taken for granted.
    static func values(in data: Data) -> [Value]? {
        var values: [Value] = []
        var place = data.startIndex
        while place < data.endIndex {
            guard let value = value(in: data, at: place) else { return nil }
            values.append(value)
            place += value.whole.count
        }
        return values
    }

    /// The first value, whatever comes behind it.
    static func first(in data: Data) -> Value? { value(in: data, at: data.startIndex) }

    private static func value(in data: Data, at start: Int) -> Value? {
        // Kinds above 30 take more bytes, and certificates have none of those.
        guard data.endIndex - start >= 2, data[start] & 0x1F != 0x1F else { return nil }
        var place = start + 2
        var length = Int(data[start + 1])
        if length > 0x7F {
            let count = length & 0x7F
            guard (1...4).contains(count), data.endIndex - place >= count else { return nil }
            length = data[place..<place + count].reduce(0) { $0 << 8 | Int($1) }
            place += count
        }
        guard data.endIndex - place >= length else { return nil }
        return Value(kind: data[start], content: Data(data[place..<place + length]), whole: Data(data[start..<place + length]))
    }

    // MARK: - Writing

    static func value(_ kind: UInt8, _ content: Data) -> Data {
        guard content.count > 0x7F else { return Data([kind, UInt8(content.count)]) + content }
        let length = withUnsafeBytes(of: UInt32(content.count).bigEndian) { Data($0.drop { $0 == 0 }) }
        return Data([kind, 0x80 | UInt8(length.count)]) + length + content
    }

    static func list(_ parts: Data...) -> Data { value(Kind.list, parts.reduce(Data(), +)) }

    /// Sets go in the order of their bytes, so that everybody writes the same one the same way.
    static func set(_ parts: [Data], kind: UInt8 = Kind.set) -> Data {
        value(kind, parts.sorted { $0.lexicographicallyPrecedes($1) }.reduce(Data(), +))
    }

    static func number(_ number: UInt8) -> Data { value(Kind.number, Data(number > 0x7F ? [0, number] : [number])) }
    static func bits(_ content: Data) -> Data { value(Kind.bits, Data([0]) + content) }
    static let nothing = Data([Kind.nothing, 0])

    /// The name of something in numbers, like 2.5.4.3.
    static func name(_ text: String) -> Data {
        let numbers = text.split(separator: ".").compactMap { UInt32($0) }
        guard numbers.count > 1 else { return value(Kind.name, Data()) }
        let content = ([numbers[0] * 40 + numbers[1]] + numbers.dropFirst(2)).reduce(into: Data()) { content, number in
            var groups = [UInt8(number & 0x7F)]
            var rest = number >> 7
            while rest > 0 {
                groups.insert(UInt8(rest & 0x7F) | 0x80, at: 0)
                rest >>= 7
            }
            content += groups
        }
        return value(Kind.name, content)
    }

    // MARK: - Dates

    static func date(_ date: Date) -> Data { value(Kind.date, Data((format(years: 2).string(from: date)).utf8)) }

    static func date(from value: Value) -> Date? {
        let text = String(decoding: value.content, as: UTF8.self)
        switch value.kind {
        case Kind.date: return format(years: 2).date(from: text)
        case Kind.longDate: return format(years: 4).date(from: text)
        default: return nil
        }
    }

    private static func format(years: Int) -> DateFormatter {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = TimeZone(secondsFromGMT: 0)
        format.dateFormat = String(repeating: "y", count: years) + "MMddHHmmss'Z'"
        // Two digits mean 1950 to 2049.
        format.twoDigitStartDate = Date(timeIntervalSince1970: -631_152_000)
        return format
    }
}
