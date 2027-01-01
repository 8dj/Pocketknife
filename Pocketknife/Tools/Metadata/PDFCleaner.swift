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
        let writers = Set(comments(in: document).compactMap(\.userName)).filter { !$0.isEmpty }
        if !writers.isEmpty { found.append(HiddenDetail(.person, "Comments by", writers.sorted().joined(separator: ", "))) }
        if !PhotoNotes.inJPEGs(data).isEmpty { found.append(HiddenDetail(.identifier, "Notes in its photos", "Yes")) }
        if hasHistory(data) { found.append(HiddenDetail(.identifier, "Editing history", "Yes")) }
        return found.sorted { $0.kind < $1.kind }
    }

    private static func comments(in document: PDFDocument) -> [PDFAnnotation] {
        (0..<document.pageCount).flatMap { document.page(at: $0)?.annotations ?? [] }
    }

    /// Word and Acrobat pack the second set of notes, and then only a copy that iOS writes shows that it is there.
    private static func hasHistory(_ data: Data) -> Bool {
        if !PDFNotes.history(in: data).isEmpty { return true }
        guard data.range(of: Data("/ObjStm".utf8)) != nil, let document = PDFDocument(data: data) else { return false }
        // Without a change iOS may hand back the file as it was.
        document.documentAttributes = [:]
        return document.dataRepresentation().map { !PDFNotes.history(in: $0).isEmpty } ?? false
    }

    static func clean(_ data: Data) throws -> Data {
        guard let document = PDFDocument(data: data), !document.isLocked else { throw CleaningError.unreadable }
        let start = Date()
        document.documentAttributes = [:]
        // What they say stays, because people can see that.
        for comment in comments(in: document) { (comment.userName, comment.modificationDate) = (nil, nil) }
        let attempts: [() -> Data?] = [{ document.dataRepresentation() }, { redraw(document) }]
        for attempt in attempts {
            if let result = attempt().map(PDFNotes.wiped), isClean(result, since: start) { return result }
        }
        throw CleaningError.incomplete
    }

    /// Nothing may be left, except for the date of today and the name of iOS. It writes those into every PDF it makes,
    /// and wiping them is only possible while it doesn't pack them.
    private static func isClean(_ data: Data, since start: Date) -> Bool {
        guard let document = PDFDocument(data: data), !hasHistory(data), PhotoNotes.inJPEGs(data).isEmpty,
              comments(in: document).allSatisfy({ $0.userName?.isEmpty ?? true }) else { return false }
        return (document.documentAttributes ?? [:]).allSatisfy { key, value in
            switch key as? PDFDocumentAttribute ?? PDFDocumentAttribute(rawValue: key as? String ?? "") {
            // Dates in PDFs have no fractions of a second.
            case .creationDateAttribute, .modificationDateAttribute: return (value as? Date).map { $0 > start.addingTimeInterval(-2) } ?? false
            case .producerAttribute: return (value as? String)?.contains("Quartz PDFContext") == true
            default: return (value as? String)?.isEmpty == true || (value as? [String])?.isEmpty == true
            }
        }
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
