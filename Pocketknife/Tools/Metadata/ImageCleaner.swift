import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Photos and other pictures. The picture itself is copied as it is, so it doesn't lose quality.
enum ImageCleaner {
    static func details(of data: Data) throws -> [HiddenDetail] {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0 else { throw CleaningError.unreadable }
        let all = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
        func group(_ key: CFString) -> [CFString: Any] { all[key] as? [CFString: Any] ?? [:] }
        let gps = group(kCGImagePropertyGPSDictionary), exif = group(kCGImagePropertyExifDictionary)
        let tiff = group(kCGImagePropertyTIFFDictionary), iptc = group(kCGImagePropertyIPTCDictionary)
        let extra = group(kCGImagePropertyExifAuxDictionary), png = group(kCGImagePropertyPNGDictionary)

        func text(_ value: Any?) -> String? { (value as? String) ?? (value as? [String])?.joined(separator: ", ") }
        var found: [HiddenDetail?] = []
        if let latitude = gps[kCGImagePropertyGPSLatitude] as? Double, let longitude = gps[kCGImagePropertyGPSLongitude] as? Double {
            let north = gps[kCGImagePropertyGPSLatitudeRef] as? String == "S" ? -latitude : latitude
            let east = gps[kCGImagePropertyGPSLongitudeRef] as? String == "W" ? -longitude : longitude
            found.append(HiddenDetail(.place, "Place", String(format: "%.5f, %.5f", north, east), latitude: north, longitude: east))
        } else if !gps.isEmpty {
            found.append(HiddenDetail(.place, "Place", "Partly"))
        }
        let taken = text(exif[kCGImagePropertyExifDateTimeOriginal]) ?? text(tiff[kCGImagePropertyTIFFDateTime]) ?? text(png[kCGImagePropertyPNGCreationTime])
        found.append(HiddenDetail(.date, "Taken", optional: taken.map(date)))
        let maker = text(tiff[kCGImagePropertyTIFFMake]), model = text(tiff[kCGImagePropertyTIFFModel])
        found.append(HiddenDetail(.device, "Camera", optional: maker == "Apple" ? model : [maker, model].compactMap { $0 }.joined(separator: " ")))
        found.append(HiddenDetail(.device, "Lens", optional: text(exif[kCGImagePropertyExifLensModel])))
        found.append(HiddenDetail(.software, "Software", optional: text(tiff[kCGImagePropertyTIFFSoftware]) ?? text(png[kCGImagePropertyPNGSoftware])))
        found.append(HiddenDetail(.person, "Author", optional: text(tiff[kCGImagePropertyTIFFArtist]) ?? text(iptc[kCGImagePropertyIPTCByline]) ?? text(png[kCGImagePropertyPNGAuthor])))
        found.append(HiddenDetail(.person, "Owner", optional: text(exif[kCGImagePropertyExifCameraOwnerName]) ?? text(extra[kCGImagePropertyExifAuxOwnerName])))
        found.append(HiddenDetail(.person, "Copyright", optional: text(tiff[kCGImagePropertyTIFFCopyright]) ?? text(iptc[kCGImagePropertyIPTCCopyrightNotice])))
        found.append(HiddenDetail(.text, "Caption", optional: text(iptc[kCGImagePropertyIPTCCaptionAbstract]) ?? text(tiff[kCGImagePropertyTIFFImageDescription]) ?? text(png[kCGImagePropertyPNGDescription])))
        found.append(HiddenDetail(.text, "Keywords", optional: text(iptc[kCGImagePropertyIPTCKeywords])))
        found.append(HiddenDetail(.text, "Comment", optional: text(exif[kCGImagePropertyExifUserComment])))
        found.append(HiddenDetail(.identifier, "Camera serial number", optional: text(exif[kCGImagePropertyExifBodySerialNumber]) ?? text(extra[kCGImagePropertyExifAuxSerialNumber])))
        if !group(kCGImagePropertyMakerAppleDictionary).isEmpty { found.append(HiddenDetail(.identifier, "Apple’s own notes", "Yes")) }
        if let count = labels(in: source), count > 0 { found.append(HiddenDetail(.identifier, "Other labels", "\(count)")) }
        return found.compactMap { $0 }.sorted { $0.kind < $1.kind }
    }

    static func clean(_ data: Data) throws -> Data {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let type = CGImageSourceGetType(source) else { throw CleaningError.unreadable }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
        // Which way is up isn't a secret, and without it many photos would lie on their side.
        let up = properties[kCGImagePropertyOrientation] as? UInt32 ?? 1
        for attempt in [copy, redraw] {
            if let result = attempt(source, type, up), (try? details(of: result))?.isEmpty == true { return result }
        }
        throw CleaningError.incomplete
    }

    /// Takes the packed picture over as it is and leaves the notes behind.
    private static func copy(_ source: CGImageSource, _ type: CFString, _ up: UInt32) -> Data? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, type, CGImageSourceGetCount(source), nil) else { return nil }
        // Which way is up has to be one of the notes. As an option of its own, iOS refuses it together with them.
        let notes = CGImageMetadataCreateMutable()
        CGImageMetadataSetValueMatchingImageProperty(notes, kCGImagePropertyTIFFDictionary, kCGImagePropertyTIFFOrientation, NSNumber(value: up))
        let options: [CFString: Any] = [
            kCGImageDestinationMetadata: notes, kCGImageDestinationMergeMetadata: false,
            kCGImageMetadataShouldExcludeXMP: true, kCGImageMetadataShouldExcludeGPS: true
        ]
        guard CGImageDestinationCopyImageSource(destination, source, options as CFDictionary, nil) else { return nil }
        // HEIC photos keep their newer notes in spite of that.
        return PhotoNotes.withoutTexts(output as Data)
    }

    /// For kinds that can't be copied that way. Packs the picture again at high quality.
    private static func redraw(_ source: CGImageSource, _ type: CFString, _ up: UInt32) -> Data? {
        let output = NSMutableData()
        let count = CGImageSourceGetCount(source)
        // Some kinds can be read but not written.
        let writable = (CGImageDestinationCopyTypeIdentifiers() as? [String] ?? []).contains(type as String) ? type : UTType.jpeg.identifier as CFString
        guard let destination = CGImageDestinationCreateWithData(output, writable, count, nil) else { return nil }
        for index in 0..<count {
            guard let image = CGImageSourceCreateImageAtIndex(source, index, nil) else { return nil }
            CGImageDestinationAddImage(destination, image, [
                kCGImagePropertyOrientation: up, kCGImageDestinationLossyCompressionQuality: 0.95
            ] as [CFString: Any] as CFDictionary)
        }
        return CGImageDestinationFinalize(destination) ? output as Data : nil
    }

    /// Programs can add labels of their own, such as an editing history or "made with AI".
    private static func labels(in source: CGImageSource) -> Int? {
        guard let metadata = CGImageSourceCopyMetadataAtIndex(source, 0, nil),
              let tags = CGImageMetadataCopyTags(metadata) as? [CGImageMetadataTag] else { return nil }
        // The basics are listed above, or only say how big the picture is, which way is up and how bright it may shine.
        let known: Set<String> = ["exif", "exifEX", "tiff", "aux", "iio", "HDRGainMap", "hdrgm", "apdi"]
        return tags.filter { tag in
            guard let prefix = CGImageMetadataTagCopyPrefix(tag) as String? else { return true }
            let name = CGImageMetadataTagCopyName(tag) as String? ?? ""
            return !known.contains(prefix) && !(prefix == "xmp" && ["CreateDate", "ModifyDate", "CreatorTool"].contains(name))
        }.count
    }

    /// "2026:12:14 18:42:07" is how cameras write it.
    private static func date(_ text: String) -> String {
        let reader = DateFormatter()
        reader.locale = Locale(identifier: "en_US_POSIX")
        reader.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return reader.date(from: text)?.formatted(date: .abbreviated, time: .shortened) ?? text
    }
}
