import Foundation

/// MP3 files keep everything about a song in a block at the start and a small one at the end.
/// The music in between doesn't change.
enum MP3Cleaner {
    static func clean(_ data: Data) -> Data {
        var music = Data(data)
        // A block can follow another one.
        while let length = startBlock(of: music) { music = Data(music.dropFirst(length)) }
        // "TAG" starts exactly 128 bytes before the end. APE tags sit before it or take its place.
        while true {
            if music.count >= 128, music.suffix(128).prefix(3) == Data("TAG".utf8) {
                music = Data(music.dropLast(128))
            } else if let length = apeBlock(of: music) {
                music = Data(music.dropLast(length))
            } else {
                return music
            }
        }
    }

    /// The length of an ID3 block at the start, including its header.
    private static func startBlock(of data: Data) -> Int? {
        guard data.count > 10, data.prefix(3) == Data("ID3".utf8) else { return nil }
        let size = (6..<10).reduce(0) { $0 << 7 | Int(data[$1] & 0x7F) }
        let total = size + 10 + (data[5] & 0x10 != 0 ? 10 : 0)
        return total <= data.count ? total : nil
    }

    private static func apeBlock(of data: Data) -> Int? {
        guard data.count >= 32 else { return nil }
        let footer = Data(data.suffix(32))
        guard footer.prefix(8) == Data("APETAGEX".utf8) else { return nil }
        func number(_ place: Int) -> Int { (0..<4).reduce(0) { $0 | Int(footer[place + $1]) << ($1 * 8) } }
        let total = number(12) + (number(20) & 0x8000_0000 != 0 ? 32 : 0)
        return total >= 32 && total <= data.count ? total : nil
    }
}
