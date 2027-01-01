import Foundation

/// The notes in a PDF that PDFKit doesn't tell about, leaves in, or puts in by itself.
///
/// They are overwritten and not cut out. Everything in a PDF is found by counting bytes, so nothing may move.
/// This needs a PDF that isn't packed, which is how iOS writes all of them.
enum PDFNotes {
    /// The table with the author, the dates and the program. iOS writes one with today's date into every PDF.
    static func facts(in file: Data) -> [Range<Int>] {
        references(to: "/Info", in: file).flatMap { objects($0.name, in: file) }.compactMap { object in
            guard let open = file.range(of: Data("<<".utf8), in: object)?.upperBound,
                  let close = file.range(of: Data(">>".utf8), options: .backwards, in: open..<object.upperBound)?.lowerBound else { return nil }
            return open..<close
        }
        .filter { says(something: $0, in: file) }
    }

    /// A second set of notes that programs like Acrobat and Word add, for the whole document or one picture.
    /// Both where the file points to them and what they say.
    static func history(in file: Data) -> [Range<Int>] {
        references(to: "/Metadata", in: file).flatMap { reference in
            [reference.place] + objects(reference.name, in: file).compactMap { object in
                guard let start = file.range(of: Data("stream".utf8), in: object)?.upperBound,
                      let end = file.range(of: Data("endstream".utf8), options: .backwards, in: start..<object.upperBound)?.lowerBound,
                      let text = file[start..<end].firstIndex(where: { !isSpace($0) }) else { return nil }
                return text..<end
            }
        }
        .filter { says(something: $0, in: file) }
    }

    /// When something was made or changed, such as "/M (D:20261214184207Z)" for a comment.
    static func dates(in file: Data) -> [Range<Int>] {
        file.places(of: "(D:").compactMap { place in
            guard file[(place + 3)...].prefix(4).filter(isDigit).count == 4,
                  let end = file[place...].prefix(40).firstIndex(of: UInt8(ascii: ")")) else { return nil }
            // Only right after the name of a field. Anywhere else somebody may have written that on a page.
            let name = file[..<place].suffix(40).reversed().drop(while: isSpace).prefix { !isSpace($0) && $0 != UInt8(ascii: ")") }
            return name.last == UInt8(ascii: "/") ? place + 1..<end : nil
        }
    }

    static func wiped(_ file: Data) -> Data {
        var file = file
        for part in PhotoNotes.inJPEGs(file) { file.replaceSubrange(part, with: Data(count: part.count)) }
        for part in facts(in: file) + history(in: file) + dates(in: file) {
            file.replaceSubrange(part, with: Data(repeating: UInt8(ascii: " "), count: part.count))
        }
        return file
    }

    // MARK: - Finding things

    /// "/Info 12 0 R" says that it is in object "12 0".
    private static func references(to key: String, in file: Data) -> [(name: String, place: Range<Int>)] {
        file.places(of: key).compactMap { start in
            let rest = file[(start + key.utf8.count)...].prefix(40)
            let words = rest.split(maxSplits: 3, whereSeparator: isSpace).prefix(3)
            guard words.count == 3, rest.first.map(isSpace) == true, words[0].allSatisfy(isDigit), words[1].allSatisfy(isDigit),
                  words[2].first == UInt8(ascii: "R") else { return nil }
            return ("\(String(decoding: words[0], as: UTF8.self)) \(String(decoding: words[1], as: UTF8.self))", start..<words[2].startIndex + 1)
        }
    }

    /// Files that were changed can have more than one version of an object.
    private static func objects(_ name: String, in file: Data) -> [Range<Int>] {
        file.places(of: "\(name) obj").compactMap { start in
            guard start == file.startIndex || !isDigit(file[start - 1]) else { return nil }
            return file.range(of: Data("endobj".utf8), in: start..<file.endIndex).map { start..<$0.lowerBound }
        }
    }

    private static func says(something part: Range<Int>, in file: Data) -> Bool { file[part].contains { !isSpace($0) } }
    private static func isDigit(_ letter: UInt8) -> Bool { (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(letter) }
    private static func isSpace(_ letter: UInt8) -> Bool { [0, 9, 10, 12, 13, 32].contains(letter) }
}
