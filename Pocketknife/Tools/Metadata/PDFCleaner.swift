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
        if hasHistory(data) { found.append(HiddenDetail(.identifier, "Editing history", "Yes")) }
        return found.sorted { $0.kind < $1.kind }
    }

    /// A second set of notes that programs like Acrobat and Word add. It is often packed, so looking for text isn't enough.
    private static func hasHistory(_ data: Data) -> Bool {
        guard let provider = CGDataProvider(data: data as CFData), let catalog = CGPDFDocument(provider)?.catalog else { return false }
        var notes: CGPDFStreamRef?
        return CGPDFDictionaryGetStream(catalog, "Metadata", &notes) && notes != nil
    }

    static func clean(_ data: Data) throws -> Data {
        guard let document = PDFDocument(data: data), !document.isLocked else { throw CleaningError.unreadable }
        let start = Date()
        document.documentAttributes = [:]
        for attempt in [document.dataRepresentation(), redraw(document)] {
            if let attempt, isClean(attempt, since: start) { return attempt }
        }
        throw CleaningError.incomplete
    }

    /// iOS writes the date of today and its own name into every PDF it makes. Nothing else may be in there.
    private static func isClean(_ data: Data, since start: Date) -> Bool {
        guard let document = PDFDocument(data: data), !hasHistory(data) else { return false }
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
