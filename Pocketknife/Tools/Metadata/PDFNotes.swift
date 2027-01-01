import Foundation

/// The notes in a PDF that PDFKit doesn't tell about, or puts in by itself.
///
/// They are overwritten and not cut out. Nothing moves that way, so every reference inside the file stays right.
enum PDFNotes {
    /// Photos bring their own notes, such as the place and the camera. They are in a PDF just as they came.
    static func inPhotos(_ file: Data) -> [Range<Int>] {
        var found: [Range<Int>] = []
        for mark in ["Exif\0\0", "http://ns.adobe.com/xap/1.0/\0", "http://ns.adobe.com/xmp/extension/\0", "Photoshop 3.0\0"] {
            for place in places(of: mark, in: file) where place >= file.startIndex + 4 {
                // In front of the name is what kind of part it is, and how long.
                let isNote = file[place - 4] == 0xFF && [0xE1, 0xED].contains(file[place - 3])
                let end = place - 2 + Int(file[place - 2]) << 8 + Int(file[place - 1])
                if isNote, end > place, end <= file.endIndex { found.append(place..<end) }
            }
        }
        return found
    }

    /// The table with the author, the dates and the program. iOS writes one with today's date into every PDF.
    static func facts(in file: Data) -> [Range<Int>] {
        var found: [Range<Int>] = []
        for name in Set(places(of: "/Info", in: file).compactMap { reference(in: file[($0 + 5)...]) }) {
            // A file that was changed can have more than one version of it.
            for place in places(of: "\(name) obj", in: file) where place == file.startIndex || !isDigit(file[place - 1]) {
                guard let end = file.range(of: Data("endobj".utf8), in: place..<file.endIndex)?.lowerBound,
                      let open = file.range(of: Data("<<".utf8), in: place..<end)?.upperBound,
                      let close = file.range(of: Data(">>".utf8), options: .backwards, in: open..<end)?.lowerBound else { continue }
                if file[open..<close].contains(where: { !isSpace($0) }) { found.append(open..<close) }
            }
        }
        return found
    }

    static func wiped(_ file: Data) -> Data {
        var file = file
        for part in inPhotos(file) { file.replaceSubrange(part, with: Data(count: part.count)) }
        for part in facts(in: file) { file.replaceSubrange(part, with: Data(repeating: UInt8(ascii: " "), count: part.count)) }
        return file
    }

    /// "12 0" in " 12 0 R".
    private static func reference(in rest: Data) -> String? {
        let words = rest.prefix(40).split(whereSeparator: isSpace).prefix(3).map { String(decoding: $0, as: UTF8.self) }
        guard words.count == 3, UInt(words[0]) != nil, UInt(words[1]) != nil, words[2].hasPrefix("R") else { return nil }
        return "\(words[0]) \(words[1])"
    }

    private static func places(of text: String, in file: Data) -> [Int] {
        let wanted = Data(text.utf8)
        var places: [Int] = [], start = file.startIndex
        while let next = file.range(of: wanted, in: start..<file.endIndex) {
            places.append(next.lowerBound)
            start = next.upperBound
        }
        return places
    }

    private static func isDigit(_ letter: UInt8) -> Bool { (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(letter) }
    private static func isSpace(_ letter: UInt8) -> Bool { [0, 9, 10, 12, 13, 32].contains(letter) }
}
