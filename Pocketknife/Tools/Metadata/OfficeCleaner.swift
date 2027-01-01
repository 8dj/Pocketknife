import Foundation

/// Word, Excel and PowerPoint files. They are zip files with a few pages about the document and its author.
enum OfficeCleaner {
    static let extensions: Set<String> = ["docx", "xlsx", "pptx", "docm", "xlsm", "pptm", "dotx", "xltx", "potx"]

    /// Replacements with nothing in them. The files have to stay, because others refer to them.
    private static let emptyPages = [
        "docProps/core.xml": #"<?xml version="1.0" encoding="UTF-8" standalone="yes"?><cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"/>"#,
        "docProps/app.xml": #"<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Properties xmlns="http://schemas.openxmlformats.org/officeDocument/2006/extended-properties"/>"#,
        "docProps/custom.xml": #"<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Properties xmlns="http://schemas.openxmlformats.org/officeDocument/2006/custom-properties"/>"#
    ]

    private static let facts: [(tag: String, kind: HiddenDetail.Kind, title: String)] = [
        ("dc:creator", .person, "Author"), ("cp:lastModifiedBy", .person, "Last changed by"), ("Manager", .person, "Manager"),
        ("Company", .person, "Company"), ("dcterms:created", .date, "Created"), ("dcterms:modified", .date, "Changed"),
        ("Application", .software, "Made with"), ("dc:title", .text, "Title"), ("dc:subject", .text, "Subject"),
        ("dc:description", .text, "Notes"), ("cp:keywords", .text, "Keywords"), ("TotalTime", .text, "Minutes of editing")
    ]

    static func details(of data: Data) throws -> [HiddenDetail] {
        let archive = try ZipArchive(data)
        let pages = archive.entries.filter { emptyPages[$0.name] != nil }.compactMap { $0.content.map { String(decoding: $0, as: UTF8.self) } }
        guard archive.entries.contains(where: { $0.name == "[Content_Types].xml" }) else { throw CleaningError.unreadable }
        var found = facts.compactMap { fact in
            pages.lazy.compactMap { text(of: fact.tag, in: $0) }.first.flatMap { HiddenDetail(fact.kind, fact.title, optional: $0) }
        }
        var people: Set<String> = []
        for entry in archive.entries where canNamePeople(entry.name) {
            guard let page = entry.content.map({ String(decoding: $0, as: UTF8.self) }) else { continue }
            people.formUnion(matches(of: #"w:author="([^"]+)""#, in: page))
        }
        people.subtract(["Author"])
        if !people.isEmpty { found.append(HiddenDetail(.person, "In comments and changes", people.sorted().joined(separator: ", "))) }
        return found.sorted { $0.kind < $1.kind }
    }

    /// `cleanPicture` gets every picture inside the document, which can have hidden details of its own.
    static func clean(_ data: Data, cleanPicture: (Data) -> Data?) throws -> Data {
        var archive = try ZipArchive(data)
        for index in archive.entries.indices {
            let name = archive.entries[index].name
            if let page = emptyPages[name] {
                archive.entries[index].replace(with: Data(page.utf8))
            } else if name.contains("/media/"), ["jpg", "jpeg", "png", "tif", "tiff", "heic"].contains(name.split(separator: ".").last?.lowercased() ?? "") {
                if let picture = archive.entries[index].content.flatMap(cleanPicture) { archive.entries[index].replace(with: picture) }
            } else if canNamePeople(name), let content = archive.entries[index].content {
                let page = String(decoding: content, as: UTF8.self)
                var anonymous = page
                for (pattern, replacement) in [(#"w:author="[^"]*""#, #"w:author="Author""#), (#"w:initials="[^"]*""#, #"w:initials="A""#), (#" w:date="[^"]*""#, "")] {
                    anonymous = anonymous.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
                }
                if anonymous != page { archive.entries[index].replace(with: Data(anonymous.utf8)) }
            }
        }
        return archive.data()
    }

    /// Comments and tracked changes carry the name of whoever made them.
    private static func canNamePeople(_ name: String) -> Bool { name.hasPrefix("word/") && name.hasSuffix(".xml") && !name.contains("/theme/") }

    private static func text(of tag: String, in page: String) -> String? {
        matches(of: "<\(tag)(?: [^>]*)?>([^<]+)</\(tag)>", in: page).first.map { text in
            [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&apos;", "'"), ("&amp;", "&")].reduce(text) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
        }
    }

    private static func matches(of pattern: String, in text: String) -> [String] {
        guard let expression = try? NSRegularExpression(pattern: pattern) else { return [] }
        return expression.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            Range(match.range(at: 1), in: text).map { String(text[$0]) }
        }
    }
}
