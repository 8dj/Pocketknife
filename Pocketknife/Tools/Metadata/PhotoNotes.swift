import Foundation

/// The notes inside packed photos, found without unpacking the photo itself.
///
/// They are overwritten and not cut out. Everything else in such a file is found by counting bytes, so nothing may move.
enum PhotoNotes {
    /// Where the camera and programs wrote into JPEGs. It works for every JPEG in a file, such as all the photos in a PDF.
    static func inJPEGs(_ file: Data) -> [Range<Int>] {
        var found: [Range<Int>] = []
        for mark in ["Exif\0\0", "http://ns.adobe.com/xap/1.0/\0", "http://ns.adobe.com/xmp/extension/\0", "Photoshop 3.0\0"] {
            for place in file.places(of: mark) where place >= file.startIndex + 4 {
                // In front of the name is what kind of part it is, and how long.
                let isNote = file[place - 4] == 0xFF && [0xE1, 0xED].contains(file[place - 3])
                let end = place - 2 + Int(file[place - 2]) << 8 + Int(file[place - 1])
                if isNote, end > place, end <= file.endIndex { found.append(place..<end) }
            }
        }
        return found.sorted { $0.lowerBound < $1.lowerBound }
    }

    /// Newer notes are plain text. In HEIC photos they are the only ones that iOS can't take out.
    static func texts(in file: Data) -> [Range<Int>] {
        file.places(of: "<x:xmpmeta").compactMap { start in
            guard let end = file.range(of: Data("</x:xmpmeta>".utf8), in: start..<file.endIndex)?.upperBound else { return nil }
            let text = file[start..<end]
            return text.elementsEqual(blank(text.count)) || isTechnical(text) ? nil : start..<end
        }
    }

    static func withoutTexts(_ file: Data) -> Data {
        var file = file
        for part in texts(in: file) { file.replaceSubrange(part, with: blank(part.count)) }
        return file
    }

    /// iPhones also keep there how bright the parts of a photo may shine. Without that it would look dull.
    private static func isTechnical(_ text: Data) -> Bool {
        func says(_ words: [String]) -> Bool { words.contains { text.range(of: Data($0.utf8)) != nil } }
        return says(["HDRGainMap", "hdr-gain-map", "AuxiliaryImage", "depthData"])
            && !says(["<dc:", " dc:", "photoshop:", "xmp:", "xmpMM:", "exif:", "Iptc4xmp", "mwg-rs:", "tiff:Artist", "tiff:Model"])
    }

    /// A note that says nothing, as long as the one before.
    private static func blank(_ count: Int) -> Data {
        let note = #"<x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#"/></x:xmpmeta>"#
        return Data((count < note.utf8.count ? "" : note).utf8) + Data(repeating: UInt8(ascii: " "), count: count < note.utf8.count ? count : count - note.utf8.count)
    }
}

extension Data {
    /// Every place where this text begins.
    func places(of text: String) -> [Int] {
        let wanted = Data(text.utf8)
        var places: [Int] = [], start = startIndex
        while let next = range(of: wanted, in: start..<endIndex) {
            places.append(next.lowerBound)
            start = next.upperBound
        }
        return places
    }
}
