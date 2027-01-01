import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

func picture(_ type: UTType) -> Data {
    let size = 64
    let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    for step in 0..<8 {
        context.setFillColor(red: CGFloat(step) / 8, green: 0.4, blue: 1 - CGFloat(step) / 8, alpha: 1)
        context.fill(CGRect(x: step * 8, y: 0, width: 8, height: size))
    }
    let output = NSMutableData()
    let destination = CGImageDestinationCreateWithData(output, type.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, context.makeImage()!, [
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
    CGImageDestinationFinalize(destination)
    return output as Data
}

func pixels(of data: Data) -> [UInt8] {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return [] }
    var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
    CGContext(data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    return bytes
}

func tags(of data: Data) -> String {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil), let metadata = CGImageSourceCopyMetadataAtIndex(source, 0, nil), let tags = CGImageMetadataCopyTags(metadata) as? [CGImageMetadataTag] else { return "none" }
    return tags.map { "\(CGImageMetadataTagCopyPrefix($0) as String? ?? "?"):\(CGImageMetadataTagCopyName($0) as String? ?? "?")" }.joined(separator: " ")
}

func markers(of jpeg: Data) -> String {
    var at = 2, found: [String] = []
    let bytes = [UInt8](jpeg)
    while at + 4 < bytes.count, bytes[at] == 0xFF, bytes[at + 1] != 0xDA {
        let length = Int(bytes[at + 2]) << 8 + Int(bytes[at + 3])
        found.append(String(format: "%02X(%d,%@)", bytes[at + 1], length, String(decoding: bytes[(at + 4)..<min(at + 14, bytes.count)], as: UTF8.self).filter { $0.isASCII && $0.isLetter }))
        at += 2 + length
    }
    return found.joined(separator: " ")
}

func property(_ data: Data, _ key: CFString) -> String {
    let source = CGImageSourceCreateWithData(data as CFData, nil)
    let all = source.flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as? [CFString: Any] } ?? [:]
    return all[key].map { "\($0)" } ?? "nil"
}

let orientationOnly: () -> CGMutableImageMetadata = {
    let notes = CGImageMetadataCreateMutable()
    CGImageMetadataSetValueMatchingImageProperty(notes, kCGImagePropertyTIFFDictionary, kCGImagePropertyTIFFOrientation, NSNumber(value: 6))
    return notes
}
let withPath: () -> CGMutableImageMetadata = {
    let notes = CGImageMetadataCreateMutable()
    CGImageMetadataSetValueWithPath(notes, nil, "tiff:Orientation" as CFString, "6" as CFString)
    return notes
}
let variants: [(String, () -> [CFString: Any])] = [
    ("app", { [kCGImageDestinationMetadata: orientationOnly(), kCGImageDestinationMergeMetadata: false] }),
    ("kCFBooleanFalse", { [kCGImageDestinationMetadata: orientationOnly(), kCGImageDestinationMergeMetadata: kCFBooleanFalse!] }),
    ("path", { [kCGImageDestinationMetadata: withPath(), kCGImageDestinationMergeMetadata: kCFBooleanFalse!] }),
    ("empty", { [kCGImageDestinationMetadata: CGImageMetadataCreateMutable(), kCGImageDestinationMergeMetadata: kCFBooleanFalse!] }),
    ("empty+orientation", { [kCGImageDestinationMetadata: CGImageMetadataCreateMutable(), kCGImageDestinationMergeMetadata: kCFBooleanFalse!, kCGImageDestinationOrientation: 6] }),
    ("no merge key", { [kCGImageDestinationMetadata: orientationOnly()] }),
    ("exclude", { [kCGImageMetadataShouldExcludeGPS: true, kCGImageMetadataShouldExcludeXMP: true] }),
    ("app+exclude", { [kCGImageDestinationMetadata: orientationOnly(), kCGImageDestinationMergeMetadata: false, kCGImageMetadataShouldExcludeGPS: true, kCGImageMetadataShouldExcludeXMP: true] }),
    ("orientation only", { [kCGImageDestinationOrientation: 6] })
]
for type in [UTType.jpeg, .heic] {
    let original = picture(type), source = CGImageSourceCreateWithData(original as CFData, nil)!
    print("PROBE \(type.identifier): \(original.count) bytes, tags: \(tags(of: original)), orientation \(property(original, kCGImagePropertyOrientation))")
    if type == .jpeg { print("PROBE   markers: \(markers(of: original))") }
    for (name, options) in variants {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, CGImageSourceGetType(source)!, CGImageSourceGetCount(source), nil) else { print("PROBE   \(name): no destination"); continue }
        var error: Unmanaged<CFError>?
        let ok = CGImageDestinationCopyImageSource(destination, source, options() as CFDictionary, &error)
        let result = output as Data
        let details = (try? ImageCleaner.details(of: result))?.map { "\($0.title)=\($0.value)" }.joined(separator: ", ") ?? "unreadable"
        print("PROBE   \(name): \(ok) \(error.map { "\($0.takeRetainedValue())" } ?? ""), \(result.count) bytes, same picture \(pixels(of: result) == pixels(of: original)), orientation \(property(result, kCGImagePropertyOrientation)), details [\(details)], tags: \(tags(of: result))")
        if type == .jpeg { print("PROBE     markers: \(markers(of: result))") }
    }
}

// MARK: - PDF

func pdf(metadataFirst: Bool, _ notes: String) -> Data {
    let output = NSMutableData()
    let context = CGContext(consumer: CGDataConsumer(data: output)!, mediaBox: nil, [kCGPDFContextAuthor: "Nadia Example", kCGPDFContextTitle: "Contract", kCGPDFContextCreator: "Some Editor"] as CFDictionary)!
    if metadataFirst { context.addDocumentMetadata(Data(notes.utf8) as CFData) }
    var box = CGRect(x: 0, y: 0, width: 300, height: 400)
    context.beginPage(mediaBox: &box)
    context.fill(CGRect(x: 20, y: 20, width: 40, height: 40))
    context.endPage()
    if !metadataFirst { context.addDocumentMetadata(Data(notes.utf8) as CFData) }
    context.closePDF()
    return output as Data
}
let packet = "<?xpacket begin=\"\u{FEFF}\" id=\"W5M0MpCehiHzreSzNTczkc9d\"?><x:xmpmeta xmlns:x=\"adobe:ns:meta/\"><rdf:RDF xmlns:rdf=\"http://www.w3.org/1999/02/22-rdf-syntax-ns#\"><rdf:Description rdf:about=\"\" xmlns:dc=\"http://purl.org/dc/elements/1.1/\"><dc:creator><rdf:Seq><rdf:li>Nadia Example</rdf:li></rdf:Seq></dc:creator></rdf:Description></rdf:RDF></x:xmpmeta><?xpacket end=\"w\"?>"
func readable(_ data: Data) -> String { String(decoding: data.map { (32...126).contains($0) || $0 == 10 ? $0 : 46 }, as: UTF8.self).replacingOccurrences(of: "\n", with: "⏎") }
for (name, file) in [("metadata after", pdf(metadataFirst: false, packet)), ("metadata first", pdf(metadataFirst: true, packet))] {
    print("PROBE pdf \(name): details \((try? PDFCleaner.details(of: file))?.map { "\($0.title)=\($0.value)" } ?? [])")
    print("PROBE   raw: \(readable(file).prefix(3_000))")
    let clean = try? PDFCleaner.clean(file)
    print("PROBE   clean: details \(clean.flatMap { try? PDFCleaner.details(of: $0) }?.map { "\($0.title)=\($0.value)" } ?? ["failed"])")
    if let clean { print("PROBE   clean raw: \(readable(clean).suffix(1_600))") }
}
do {
    // A photo and a comment inside.
    let output = NSMutableData()
    let context = CGContext(consumer: CGDataConsumer(data: output)!, mediaBox: nil, nil)!
    var box = CGRect(x: 0, y: 0, width: 300, height: 400)
    context.beginPage(mediaBox: &box)
    let photo = CGImage(jpegDataProviderSource: CGDataProvider(data: picture(.jpeg) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    context.draw(photo, in: CGRect(x: 20, y: 20, width: 64, height: 64))
    context.endPage()
    context.closePDF()
    print("PROBE pdf with a photo: notes \(PDFNotes.inPhotos(output as Data).count), facts \(PDFNotes.facts(in: output as Data).count)")
    let document = PDFDocument(data: output as Data)!
    let comment = PDFAnnotation(bounds: CGRect(x: 100, y: 300, width: 24, height: 24), forType: .text, withProperties: nil)
    comment.contents = "Looks good to me"; comment.userName = "Nadia Example"; comment.modificationDate = Date(timeIntervalSince1970: 1_700_000_000)
    document.page(at: 0)!.addAnnotation(comment)
    let original = document.dataRepresentation()!
    print("PROBE   with a comment: details \((try? PDFCleaner.details(of: original))?.map { "\($0.title)=\($0.value)" } ?? []), notes \(PDFNotes.inPhotos(original).count)")
    let clean = try PDFCleaner.clean(original)
    print("PROBE   clean: details \(try PDFCleaner.details(of: clean).map { "\($0.title)=\($0.value)" }), Nadia \(clean.range(of: Data("Nadia".utf8)) != nil), D:2023 \(clean.range(of: Data("D:2023".utf8)) != nil), comment \(PDFDocument(data: clean)?.page(at: 0)?.annotations.first?.contents ?? "gone")")
    print("PROBE   clean raw: \(readable(clean).suffix(1_800))")
} catch { print("PROBE   failed: \(error)") }
