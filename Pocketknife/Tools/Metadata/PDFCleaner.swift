import Foundation
import PDFKit

enum PDFCleaner {
    static func details(of data: Data) throws -> [HiddenDetail] {
        guard let document = PDFDocument(data: data), !document.isLocked else { throw CleaningError.unreadable }
        let facts = document.documentAttributes ?? [:]
        func text(_ key: PDFDocumentAttribute) -> String? {
            let value = facts[key]
            if let date = value as? Date { return date.formatted(date: .abbreviated, time: .shortened) }
            return (value as? String) ?? (value as? [String])?.joined(separator: ", ")
        }
        var found = [
            HiddenDetail(.person, "Author", optional: text(.authorAttribute)),
            HiddenDetail(.date, "Created", optional: text(.creationDateAttribute)),
            HiddenDetail(.date, "Changed", optional: text(.modificationDateAttribute)),
            HiddenDetail(.software, "Made with", optional: text(.creatorAttribute)),
            HiddenDetail(.software, "Saved with", optional: text(.producerAttribute)),
            HiddenDetail(.text, "Title", optional: text(.titleAttribute)),
            HiddenDetail(.text, "Subject", optional: text(.subjectAttribute)),
            HiddenDetail(.text, "Keywords", optional: text(.keywordsAttribute))
        ].compactMap { $0 }
        if data.range(of: Data("<x:xmpmeta".utf8)) != nil { found.append(HiddenDetail(.identifier, "Editing history", "Yes")) }
        return found.sorted { $0.kind < $1.kind }
    }

    static func clean(_ data: Data) throws -> Data {
        guard let document = PDFDocument(data: data), !document.isLocked else { throw CleaningError.unreadable }
        let secrets = Set(try details(of: data))
        document.documentAttributes = [:]
        for attempt in [document.dataRepresentation(), redraw(document)] {
            // The copy gets a date and a maker of its own. What counts is that nothing of the original is left.
            if let attempt, let left = try? details(of: attempt), secrets.isDisjoint(with: left),
               !left.contains(where: { $0.title == "Editing history" }) { return attempt }
        }
        throw CleaningError.incomplete
    }

    /// Draws every page into a new file. Text stays text, but links and forms don't work anymore.
    private static func redraw(_ document: PDFDocument) -> Data? {
        let output = NSMutableData()
        guard let consumer = CGDataConsumer(data: output), let context = CGContext(consumer: consumer, mediaBox: nil, nil) else { return nil }
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { return nil }
            var box = page.bounds(for: .mediaBox)
            context.beginPage(mediaBox: &box)
            page.draw(with: .mediaBox, to: context)
            context.endPage()
        }
        context.closePDF()
        return output as Data
    }
}
