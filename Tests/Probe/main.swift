import CoreGraphics
import CoreImage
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
    return packed(context.makeImage()!, type)
}
let secrets: [CFString: Any] = [
    kCGImagePropertyOrientation: 6,
    kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 35.6595, kCGImagePropertyGPSLatitudeRef: "S", kCGImagePropertyGPSLongitude: 139.7005, kCGImagePropertyGPSLongitudeRef: "E"],
    kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2026:12:14 18:42:07", kCGImagePropertyExifLensModel: "iPhone 16 Pro Max back camera", kCGImagePropertyExifUserComment: "For Nadia"],
    kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFMake: "Apple", kCGImagePropertyTIFFModel: "iPhone 16 Pro Max", kCGImagePropertyTIFFSoftware: "27.0.1", kCGImagePropertyTIFFArtist: "Nadia Example", kCGImagePropertyTIFFOrientation: 6],
    kCGImagePropertyIPTCDictionary: [kCGImagePropertyIPTCCaptionAbstract: "At home", kCGImagePropertyIPTCByline: ["Nadia Example"]]
]
func packed(_ image: CGImage, _ type: UTType) -> Data {
    let output = NSMutableData(), destination = CGImageDestinationCreateWithData(output, type.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, image, secrets as CFDictionary)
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
func extras(_ data: Data) -> String {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return "unreadable" }
    let kinds = [("gain map", kCGImageAuxiliaryDataTypeHDRGainMap), ("ISO gain map", kCGImageAuxiliaryDataTypeISOGainMap), ("depth", kCGImageAuxiliaryDataTypeDepth), ("disparity", kCGImageAuxiliaryDataTypeDisparity)]
    return kinds.compactMap { name, kind in
        guard let info = CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, kind) as? [CFString: Any] else { return nil }
        let notes = (info[kCGImageAuxiliaryDataInfoMetadata]).map { CGImageMetadataCopyTags($0 as! CGImageMetadata).map { ($0 as! [CGImageMetadataTag]).map { "\(CGImageMetadataTagCopyPrefix($0) as String? ?? "?"):\(CGImageMetadataTagCopyName($0) as String? ?? "?")" } } ?? [] } ?? []
        return "\(name) (\((info[kCGImageAuxiliaryDataInfoData] as? Data)?.count ?? 0) bytes, \(notes))"
    }.joined(separator: ", ")
}
func look(_ name: String, _ original: Data) {
    let source = CGImageSourceCreateWithData(original as CFData, nil)!
    print("PROBE \(name): \(original.count) bytes, tags: \(tags(of: original)), extras: \(extras(original)), texts \(PhotoNotes.texts(in: original).count)")
    do {
        let clean = try ImageCleaner.clean(original), result = CGImageSourceCreateWithData(clean as CFData, nil)!
        let turn = (CGImageSourceCopyPropertiesAtIndex(result, 0, nil) as? [CFString: Any])?[kCGImagePropertyOrientation].map { "\($0)" } ?? "nil"
        let left = ["Nadia", "iPhone 16", "2026:12:14", "2026-12-14", "At home"].filter { clean.range(of: Data($0.utf8)) != nil }
        print("PROBE   clean: \(clean.count) bytes, details \((try? ImageCleaner.details(of: clean))?.map { "\($0.title)=\($0.value)" } ?? ["unreadable"]), same picture \(pixels(of: clean) == pixels(of: original)), type \(CGImageSourceGetType(result).map { $0 as String } ?? "nil") was \(CGImageSourceGetType(source).map { $0 as String } ?? "nil"), orientation \(turn), left \(left), tags: \(tags(of: clean)), extras: \(extras(clean))")
    } catch { print("PROBE   failed: \(error)") }
}
for type in [UTType.jpeg, .heic, .png, .tiff] { look(type.identifier, picture(type)) }

// A photo that shines on HDR screens, like every newer iPhone takes them.
do {
    let size = CGRect(x: 0, y: 0, width: 128, height: 96), space = CGColorSpace(name: CGColorSpace.displayP3)!
    let base = CIImage(color: CIColor(red: 0.8, green: 0.5, blue: 0.2)).cropped(to: size).settingProperties(Dictionary(uniqueKeysWithValues: secrets.map { ($0.key as String, $0.value) }))
    let shine = CIImage(color: CIColor(red: 0.6, green: 0.6, blue: 0.6)).cropped(to: CGRect(x: 0, y: 0, width: 64, height: 48))
    let context = CIContext()
    if let heic = context.heifRepresentation(of: base, format: .RGBA8, colorSpace: space, options: [.hdrGainMapImage: shine]) { look("HDR heic", heic) } else { print("PROBE no HDR heic") }
    if let jpeg = context.jpegRepresentation(of: base, colorSpace: space, options: [.hdrGainMapImage: shine]) { look("HDR jpeg", jpeg); print("PROBE   jpeg parts \(PhotoNotes.inJPEGs(jpeg).count), clean \((try? ImageCleaner.clean(jpeg)).map { PhotoNotes.inJPEGs($0).map(\.count) } ?? [])") } else { print("PROBE no HDR jpeg") }
}
// And any real photos that come with macOS.
for path in (FileManager.default.enumerator(atPath: "/System/Library/Desktop Pictures")?.compactMap { $0 as? String } ?? []).filter({ $0.hasSuffix(".heic") || $0.hasSuffix(".jpg") }).sorted().prefix(3) {
    if let data = try? Data(contentsOf: URL(fileURLWithPath: "/System/Library/Desktop Pictures/" + path)) { look(path, data) }
}

// MARK: - PDF
func say(_ name: String, _ original: Data) {
    do {
        print("PROBE pdf \(name): details \(try PDFCleaner.details(of: original).map { "\($0.title)=\($0.value)" })")
        let start = Date(), clean = try PDFCleaner.clean(original)
        print("PROBE   clean in \(Int(Date().timeIntervalSince(start) * 1000)) ms: details \(try PDFCleaner.details(of: clean).map { "\($0.title)=\($0.value)" }), \(PDFDocument(data: clean)?.page(at: 0)?.annotations.map { "\($0.type ?? "?"):\($0.contents ?? "-"):\($0.url?.absoluteString ?? "-")" } ?? []), text \(PDFDocument(data: clean)?.string ?? "nil")".replacingOccurrences(of: "\n", with: " "))
        print("BASE64 \(name.replacingOccurrences(of: " ", with: "-")) \(clean.base64EncodedString())")
    } catch { print("PROBE   failed: \(error)") }
}
for name in ["packed", "packed-only-history", "unpacked"] { say(name, try! Data(contentsOf: URL(fileURLWithPath: "Tests/Documents/\(name).pdf"))) }
do {
    let output = NSMutableData()
    let context = CGContext(consumer: CGDataConsumer(data: output)!, mediaBox: nil, [kCGPDFContextAuthor: "Nadia Example", kCGPDFContextTitle: "Contract", kCGPDFContextCreator: "Some Editor"] as CFDictionary)!
    var box = CGRect(x: 0, y: 0, width: 300, height: 400)
    context.beginPage(mediaBox: &box)
    context.draw(CGImage(jpegDataProviderSource: CGDataProvider(data: picture(.jpeg) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!, in: CGRect(x: 20, y: 20, width: 64, height: 64))
    context.endPage()
    context.addDocumentMetadata(Data(#"<x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#"><rdf:Description rdf:about="" xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:creator>Nadia Example</dc:creator></rdf:Description></rdf:RDF></x:xmpmeta>"#.utf8) as CFData)
    context.closePDF()
    let document = PDFDocument(data: output as Data)!
    let comment = PDFAnnotation(bounds: CGRect(x: 100, y: 300, width: 24, height: 24), forType: .text, withProperties: nil)
    comment.contents = "Looks good to me"; comment.userName = "Nadia Example"; comment.modificationDate = Date(timeIntervalSince1970: 1_700_000_000)
    document.page(at: 0)!.addAnnotation(comment)
    say("made by iOS", document.dataRepresentation()!)
}
