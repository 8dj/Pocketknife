import AVFoundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers
import XCTest
@testable import Pocketknife

/// Makes files that say a lot about their owner, cleans them, and looks for anything that is left.
final class CleanerTests: XCTestCase {
    private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)

    override func setUpWithError() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    // MARK: - Pictures

    func testPictures() throws {
        for type in [UTType.jpeg, .heic, .png, .tiff] {
            let original = try picture(type)
            let before = try ImageCleaner.details(of: original)
            print("CLEANER \(type.identifier) before: \(before.map { "\($0.title)=\($0.value)" })")
            XCTAssertTrue(before.contains { $0.kind == .device && $0.value.contains("iPhone") }, "\(type): \(before)")
            if type != .png { XCTAssertEqual(before.first { $0.kind == .place }?.latitude ?? 0, -35.6595, accuracy: 0.001, "\(type)") }

            let clean = try ImageCleaner.clean(original)
            XCTAssertEqual(try ImageCleaner.details(of: clean), [], "\(type)")
            for secret in ["iPhone 16", "Nadia", "2026:12:14"] { XCTAssertNil(clean.range(of: Data(secret.utf8)), "\(type) still says \(secret)") }

            let source = try XCTUnwrap(CGImageSourceCreateWithData(clean as CFData, nil))
            XCTAssertEqual(CGImageSourceGetType(source) as String?, type.identifier, "The kind of file changed")
            let properties = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
            XCTAssertEqual(properties[kCGImagePropertyOrientation] as? Int, 6, "\(type) lies on its side now")
            XCTAssertEqual(try pixels(of: clean), try pixels(of: original), "The picture itself changed: \(type)")
        }
        XCTAssertThrowsError(try ImageCleaner.clean(Data("not a picture".utf8)))
    }

    private func picture(_ type: UTType) throws -> Data {
        let size = 64
        let context = try XCTUnwrap(CGContext(
            data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        for step in 0..<8 {
            context.setFillColor(red: CGFloat(step) / 8, green: 0.4, blue: 1 - CGFloat(step) / 8, alpha: 1)
            context.fill(CGRect(x: step * 8, y: 0, width: 8, height: size))
        }
        let output = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(output, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try XCTUnwrap(context.makeImage()), [
            kCGImagePropertyOrientation: 6,
            kCGImagePropertyGPSDictionary: [
                kCGImagePropertyGPSLatitude: 35.6595, kCGImagePropertyGPSLatitudeRef: "S",
                kCGImagePropertyGPSLongitude: 139.7005, kCGImagePropertyGPSLongitudeRef: "E"
            ],
            kCGImagePropertyExifDictionary: [
                kCGImagePropertyExifDateTimeOriginal: "2026:12:14 18:42:07", kCGImagePropertyExifLensModel: "iPhone 16 Pro Max back camera",
                kCGImagePropertyExifUserComment: "For Nadia"
            ],
            kCGImagePropertyTIFFDictionary: [
                kCGImagePropertyTIFFMake: "Apple", kCGImagePropertyTIFFModel: "iPhone 16 Pro Max", kCGImagePropertyTIFFSoftware: "27.0.1",
                kCGImagePropertyTIFFArtist: "Nadia Example", kCGImagePropertyTIFFOrientation: 6
            ],
            kCGImagePropertyIPTCDictionary: [kCGImagePropertyIPTCCaptionAbstract: "At home", kCGImagePropertyIPTCByline: ["Nadia Example"]]
        ] as [CFString: Any] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return output as Data
    }

    private func pixels(of data: Data) throws -> [UInt8] {
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        CGContext(
            data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )?.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return bytes
    }

    // MARK: - PDF

    func testPDF() throws {
        let output = NSMutableData()
        let consumer = try XCTUnwrap(CGDataConsumer(data: output))
        let context = try XCTUnwrap(CGContext(consumer: consumer, mediaBox: nil, [
            kCGPDFContextAuthor: "Nadia Example", kCGPDFContextTitle: "Contract", kCGPDFContextCreator: "Some Editor"
        ] as CFDictionary))
        var box = CGRect(x: 0, y: 0, width: 300, height: 400)
        context.beginPage(mediaBox: &box)
        UIGraphicsPushContext(context)
        ("Hello page" as NSString).draw(at: CGPoint(x: 40, y: 200), withAttributes: [.font: UIFont.systemFont(ofSize: 20)])
        UIGraphicsPopContext()
        context.endPage()
        context.addDocumentMetadata(Data(#"<?xpacket begin="" id="W5M0MpCehiHzreSzNTczkc9d"?><x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#"><rdf:Description xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:creator>Nadia Example</dc:creator></rdf:Description></rdf:RDF></x:xmpmeta><?xpacket end="w"?>"#.utf8) as CFData)
        context.closePDF()

        let original = output as Data
        let before = try PDFCleaner.details(of: original)
        print("CLEANER pdf before: \(before.map { "\($0.title)=\($0.value)" })")
        XCTAssertEqual(before.first { $0.title == "Author" }?.value, "Nadia Example")
        XCTAssertTrue(before.contains { $0.title == "Editing history" })
        XCTAssertNotNil(readable(original).range(of: Data("xmpmeta".utf8)), "This test can’t see what is packed")

        let clean = try PDFCleaner.clean(original)
        print("CLEANER pdf after: \(try PDFCleaner.details(of: clean).map { "\($0.title)=\($0.value)" }), table: \(table(of: clean))")
        XCTAssertEqual(try PDFCleaner.details(of: clean), [])
        for secret in ["Nadia", "Contract", "Some Editor", "xmpmeta", "Quartz"] { XCTAssertNil(readable(clean).range(of: Data(secret.utf8)), "Still says \(secret)") }
        let document = try XCTUnwrap(PDFDocument(data: clean))
        XCTAssertEqual(document.pageCount, 1)
        XCTAssertTrue(document.string?.contains("Hello page") ?? false, "The text is gone: \(document.string ?? "nil")")
        XCTAssertEqual(document.page(at: 0)?.bounds(for: .mediaBox).size, box.size)
        XCTAssertThrowsError(try PDFCleaner.clean(Data("%PDF-nonsense".utf8)))
    }

    /// The comments in a PDF have names on them, and its photos can have a place.
    func testCommentsAndPhotosInPDFs() throws {
        let output = NSMutableData()
        let context = try XCTUnwrap(CGContext(consumer: XCTUnwrap(CGDataConsumer(data: output)), mediaBox: nil, nil))
        var box = CGRect(x: 0, y: 0, width: 300, height: 400)
        context.beginPage(mediaBox: &box)
        let photo = try XCTUnwrap(CGImage(
            jpegDataProviderSource: XCTUnwrap(CGDataProvider(data: picture(.jpeg) as CFData)), decode: nil, shouldInterpolate: false, intent: .defaultIntent
        ))
        context.draw(photo, in: CGRect(x: 20, y: 20, width: 64, height: 64))
        context.endPage()
        context.closePDF()
        let document = try XCTUnwrap(PDFDocument(data: output as Data))
        let comment = PDFAnnotation(bounds: CGRect(x: 100, y: 300, width: 24, height: 24), forType: .text, withProperties: nil)
        comment.contents = "Looks good to me"
        comment.userName = "Nadia Example"
        comment.modificationDate = Date(timeIntervalSince1970: 1_700_000_000)
        document.page(at: 0)?.addAnnotation(comment)
        let original = try XCTUnwrap(document.dataRepresentation()), before = try PDFCleaner.details(of: original)
        print("CLEANER comments before: \(before.map { "\($0.title)=\($0.value)" })")
        XCTAssertEqual(before.first { $0.title == "Comments by" }?.value, "Nadia Example")

        let clean = try PDFCleaner.clean(original)
        XCTAssertEqual(try PDFCleaner.details(of: clean), [])
        for secret in ["Nadia", "iPhone 16", "D:20"] { XCTAssertNil(readable(clean).range(of: Data(secret.utf8)), "Still says \(secret)") }
        let left = try XCTUnwrap(PDFDocument(data: clean)?.page(at: 0))
        XCTAssertEqual(left.annotations.first?.contents, "Looks good to me", "What a comment says isn’t hidden, so it stays")
    }

    /// Word and Acrobat pack most of it, so the names aren't readable until the file is unpacked.
    func testPDFsFromOtherPrograms() throws {
        let documents = URL(filePath: try XCTUnwrap(ProcessInfo.processInfo.environment["DOCUMENTS"], "No documents"))
        for name in ["packed.pdf", "packed-only-history.pdf", "unpacked.pdf"] {
            let original = try Data(contentsOf: documents.appending(path: name)), before = try PDFCleaner.details(of: original)
            print("CLEANER \(name) before: \(before.map { "\($0.title)=\($0.value)" })")
            XCTAssertNotNil(readable(original).range(of: Data("Nadia".utf8)), name)
            XCTAssertEqual(before.first { $0.title == "Author" }?.value, name.contains("only") ? nil : "Nadia Example", name)
            for title in ["Comments by", "Notes in its photos", "Editing history"] { XCTAssertTrue(before.contains { $0.title == title }, "\(name) has \(title)") }

            let clean = try PDFCleaner.clean(original)
            XCTAssertEqual(try PDFCleaner.details(of: clean), [], name)
            for secret in ["Nadia", "Canon", "Microsoft Word", "2026", "xmpmeta"] { XCTAssertNil(readable(clean).range(of: Data(secret.utf8)), "\(name) still says \(secret)") }
            let document = try XCTUnwrap(PDFDocument(data: clean)), page = try XCTUnwrap(document.page(at: 0))
            XCTAssertTrue(document.string?.contains("Quarterly report") ?? false, "\(name): \(document.string ?? "nil")")
            XCTAssertTrue(document.string?.contains("D:2024") ?? false, "What is written on a page has to stay")
            XCTAssertTrue(page.annotations.contains { $0.contents == "Looks good to me" }, "\(name) lost its comment")
            XCTAssertTrue(page.annotations.contains { $0.url?.host() == "example.com" }, "\(name) lost its link")
        }
    }

    /// Everything in a PDF, and its packed parts unpacked as well. A name could hide in there.
    private func readable(_ file: Data) -> Data {
        var all = file, start = file.startIndex
        while let open = file.range(of: Data("stream".utf8), in: start..<file.endIndex)?.upperBound,
              let close = file.range(of: Data("endstream".utf8), in: open..<file.endIndex) {
            // Two bytes in front say how it is packed.
            let packed = Data(file[open..<close.lowerBound].drop { $0 == 10 || $0 == 13 }.dropFirst(2))
            if let text = try? (packed as NSData).decompressed(using: .zlib) { all += text as Data }
            start = close.upperBound
        }
        return all
    }

    /// The facts as they are in the file, to see whether iOS still writes them in the open.
    private func table(of file: Data) -> String {
        guard let end = file.range(of: Data("/Info".utf8), options: .backwards)?.upperBound,
              let number = String(decoding: file[end...].prefix(12), as: UTF8.self).split(separator: " ").first,
              let start = file.range(of: Data("\(number) 0 obj".utf8))?.lowerBound else { return "not found" }
        return String(String(decoding: file[start...].prefix(260), as: UTF8.self).split(separator: "endobj")[0])
    }

    // MARK: - Video

    func testVideo() async throws {
        let original = folder.appending(path: "holiday.mov")
        try await makeVideo(at: original)
        let before = try await MediaCleaner.details(of: original)
        print("CLEANER mov before: \(before.map { "\($0.title)=\($0.value)" })")
        XCTAssertEqual(before.first { $0.kind == .place }?.longitude ?? 0, 139.7005, accuracy: 0.001)
        XCTAssertTrue(before.contains { $0.title == "Camera" && $0.value == "iPhone 16 Pro Max" })

        let clean = folder.appending(path: "clean.mov")
        try await MediaCleaner.clean(original, to: clean)
        let data = try Data(contentsOf: clean)
        for secret in ["+35.6595", "iPhone 16 Pro Max"] { XCTAssertNil(data.range(of: Data(secret.utf8)), "Still says \(secret)") }
        let asset = AVURLAsset(url: clean)
        let seconds = try await asset.load(.duration).seconds
        XCTAssertEqual(seconds, 1, accuracy: 0.15)
        let track = try await asset.loadTracks(withMediaType: .video).first
        let turn = try await XCTUnwrap(track).load(.preferredTransform)
        XCTAssertEqual(turn.b, 1, accuracy: 0.01, "The video lies on its side now")
    }

    func testPlacesInVideos() {
        XCTAssertEqual(MediaCleaner.coordinates(in: "+35.6595+139.7005+040.000/").map { [$0.0, $0.1] }, [35.6595, 139.7005])
        XCTAssertEqual(MediaCleaner.coordinates(in: "-33.9-070.6/").map { [$0.0, $0.1] }, [-33.9, -70.6])
        XCTAssertNil(MediaCleaner.coordinates(in: "somewhere"))
    }

    private func makeVideo(at url: URL) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        writer.metadata = [
            (AVMetadataIdentifier.quickTimeMetadataLocationISO6709, "+35.6595+139.7005+040.000/"), (.quickTimeMetadataMake, "Apple"),
            (.quickTimeMetadataModel, "iPhone 16 Pro Max"), (.quickTimeMetadataCreationDate, "2026-12-14T18:42:07+0900")
        ].map { identifier, value in
            let item = AVMutableMetadataItem()
            item.identifier = identifier
            item.value = value as NSString
            item.dataType = kCMMetadataBaseDataType_UTF8 as String
            return item
        }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 128, AVVideoHeightKey: 96])
        input.transform = CGAffineTransform(rotationAngle: .pi / 2)
        let pixels = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: 128, kCVPixelBufferHeightKey as String: 96
        ])
        writer.add(input)
        XCTAssertTrue(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        for frame in 0..<10 {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(10)) }
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, try XCTUnwrap(pixels.pixelBufferPool), &buffer)
            pixels.append(try XCTUnwrap(buffer), withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 10))
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(value: 10, timescale: 10))
        await writer.finishWriting()
        XCTAssertEqual(writer.status, .completed)
    }

    // MARK: - Office and music, from Tests/Tools/make-documents.py

    func testDocuments() async throws {
        let documents = try XCTUnwrap(ProcessInfo.processInfo.environment["DOCUMENTS"], "No documents")
        for name in ["letter.docx", "table.xlsx", "slides.pptx"] {
            let cleaner = try XCTUnwrap(FileCleaner(url: URL(filePath: documents).appending(path: name)))
            let before = try await cleaner.details()
            XCTAssertTrue(before.contains { $0.value == "Nadia Example" }, "\(name): \(before)")
            let copy = try await cleaner.cleanCopy()
            XCTAssertEqual(copy.lastPathComponent, name)
            let after = try await XCTUnwrap(FileCleaner(url: copy)).details()
            XCTAssertEqual(after, [], name)
        }
        XCTAssertNil(FileCleaner(url: URL(filePath: "/tmp/program.exe")))
    }

    // MARK: - Several files at once

    @MainActor
    func testSeveralFilesAreCounted() {
        let rows = CleaningModel.rows(for: [
            [HiddenDetail(.place, "Place", "Tokyo"), HiddenDetail(.date, "Taken", "Today")], [HiddenDetail(.date, "Taken", "Monday")], []
        ])
        XCTAssertEqual(rows.map(\.title), ["Place", "Taken"])
        XCTAssertEqual(rows.map(\.value), ["in 1 of 3", "in 2 of 3"])
    }
}
