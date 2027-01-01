import Foundation
import XCTest

/// The cleaners that don't need Apple's frameworks. DOCUMENTS is a folder from Tests/Tools/make-documents.py.
final class FileTests: XCTestCase {
    private let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["DOCUMENTS"] ?? "build/documents")

    func testOfficeFilesLoseTheirAuthor() throws {
        for name in ["letter.docx", "table.xlsx", "slides.pptx"] {
            let original = try Data(contentsOf: folder.appendingPathComponent(name))
            let before = try OfficeCleaner.details(of: original)
            XCTAssertTrue(before.contains { $0.value.contains("Nadia Example") }, "\(name): \(before)")
            XCTAssertTrue(before.contains { $0.title == "Created" }, "\(name): \(before)")

            let clean = try OfficeCleaner.clean(original) { _ in nil }
            XCTAssertEqual(try OfficeCleaner.details(of: clean), [], name)
            XCTAssertNil(clean.range(of: Data("Nadia".utf8)), "\(name) still has the name somewhere")
            XCTAssertEqual(try ZipArchive(clean).entries.map(\.name), try ZipArchive(original).entries.map(\.name))
            try clean.write(to: folder.appendingPathComponent("clean-\(name)"))
        }
    }

    func testPicturesInsideDocumentsAreCleaned() throws {
        let original = try Data(contentsOf: folder.appendingPathComponent("letter.docx"))
        var seen = 0
        let clean = try OfficeCleaner.clean(original) { picture in
            seen += 1
            XCTAssertEqual(picture.prefix(2), Data([0xFF, 0xD8]))
            return Data("clean picture".utf8)
        }
        XCTAssertEqual(seen, 1)
        let picture = try ZipArchive(clean).entries.first { $0.name.contains("/media/") }
        XCTAssertEqual(picture?.content, Data("clean picture".utf8))
    }

    func testDamagedFilesAreRefused() throws {
        let good = try Data(contentsOf: folder.appendingPathComponent("letter.docx"))
        for bad in [Data(), Data("PK".utf8), Data(repeating: 0, count: 100), good.prefix(good.count / 2), good.dropFirst(5_000)] {
            XCTAssertThrowsError(try OfficeCleaner.details(of: Data(bad)))
        }
        // Any single damaged byte may give nonsense, but never a crash.
        for place in stride(from: 0, to: good.count, by: 97) {
            var damaged = good
            damaged[place] ^= 0xFF
            _ = try? OfficeCleaner.clean(damaged) { _ in nil }
        }
    }

    func testNotesInPDFs() {
        let secrets = ["Nadia", "iPhone 16", "+35.65", "D:2026", "Quartz", "D:2025"]
        let before = Array("""
        %PDF-1.3
        2 0 obj
        (12 0 obj is not one of these, and neither is /Info or /Metadata)
        endobj
        12 0 obj
        << /Author (Nadia \\(Example\\) >> x) /Producer (iOS Version 26.5 \\(Build 23A1\\) Quartz PDFContext) /CreationDate (D:20261214184207Z00'00') >>
        endobj
        112 0 obj
        << /Length 9 >>
        endobj
        11 0 obj
        << /Type /Catalog /Metadata 1 0 R /Pages 3 0 R >>
        endobj
        1 0 obj
        << /Type /Metadata /Subtype /XML /Length 5 >>
        stream
        Nadia
        endstream
        endobj
        5 0 obj
        << /Type /Annot /M (D:20251214184207Z) /Contents (On (D:2024) we met) >>
        endobj
        3 0 obj
        << /Filter /DCTDecode >> stream

        """.utf8)
        let jpeg = photo([(0xE0, "JFIF\0 stays"), (0xE1, "Exif\0\0 iPhone 16"), (0xE1, "http://ns.adobe.com/xap/1.0/\0 +35.65"), (0xED, "Photoshop 3.0\0 Nadia")])
        let after = Array("\nendstream\nendobj\ntrailer\n<< /Size 13 /Root 11 0 R /Info 12 0 R /ID [ <00> <00> ] >>\nstartxref\n9\n%%EOF\n".utf8)
        let original = Data(before + jpeg + after)
        XCTAssertEqual(PhotoNotes.inJPEGs(original).count, 3)
        XCTAssertEqual(PDFNotes.facts(in: original).count, 1)
        XCTAssertEqual(PDFNotes.history(in: original).count, 2)
        XCTAssertEqual(PDFNotes.dates(in: original).count, 2)

        let clean = PDFNotes.wiped(original)
        XCTAssertEqual(clean.count, original.count, "Something moved")
        for secret in secrets {
            XCTAssertNotNil(original.range(of: Data(secret.utf8)))
            XCTAssertNil(clean.range(of: Data(secret.utf8)), "Still says \(secret)")
        }
        for rest in [
            "112 0 obj\n<< /Length 9 >>", "(12 0 obj is not one of these, and neither is /Info or /Metadata)", "JFIF\0 stays", "/Info 12 0 R", "12 0 obj\n<< ",
            "<< /Type /Catalog ", " /Pages 3 0 R >>", "(On (D:2024) we met)"
        ] { XCTAssertNotNil(clean.range(of: Data(rest.utf8)), "\(rest) is gone") }
        XCTAssertEqual(clean.suffix(after.count + 8), original.suffix(after.count + 8), "The photo itself changed")
        for left in [PhotoNotes.inJPEGs(clean), PDFNotes.facts(in: clean), PDFNotes.history(in: clean), PDFNotes.dates(in: clean)] { XCTAssertEqual(left, []) }
        XCTAssertEqual(PDFNotes.wiped(clean), clean)
        // Part of a bigger piece of data, where the first byte isn't number zero.
        XCTAssertEqual(PDFNotes.wiped((Data([1, 2, 3]) + original).dropFirst(3)), clean)

        // Cut off or damaged anywhere, it must not crash and never change the size.
        for place in 0..<original.count {
            XCTAssertEqual(PDFNotes.wiped(original.prefix(place)).count, place)
            var damaged = original
            damaged[place] ^= 0xFF
            XCTAssertEqual(PDFNotes.wiped(damaged).count, original.count)
        }
    }

    func testARealPDFLosesItsNotes() throws {
        let original = try Data(contentsOf: folder.appendingPathComponent("unpacked.pdf"))
        XCTAssertEqual([PhotoNotes.inJPEGs(original).count, PDFNotes.facts(in: original).count, PDFNotes.history(in: original).count, PDFNotes.dates(in: original).count], [1, 1, 4, 4])
        let clean = PDFNotes.wiped(original)
        XCTAssertEqual(clean.count, original.count)
        for secret in ["Canon", "Microsoft Word", "2026"] { XCTAssertNil(clean.range(of: Data(secret.utf8)), "Still says \(secret)") }
        XCTAssertEqual(PDFNotes.wiped(clean), clean)
        try clean.write(to: folder.appendingPathComponent("clean.pdf"))
    }

    func testNotesInPhotos() {
        func note(_ text: String) -> String { #"<x:xmpmeta xmlns:x="adobe:ns:meta/">\#(text)</x:xmpmeta>"# }
        let personal = note("<rdf:RDF><dc:creator>Nadia</dc:creator></rdf:RDF>" + String(repeating: " ", count: 60)), short = note("<dc:a/>")
        let shine = note(#"<rdf:Description xmlns:HDRGainMap="http://ns.apple.com/HDRGainMap/1.0/" HDRGainMap:HDRGainMapVersion="65536"/>"#)
        let both = shine.replacingOccurrences(of: "65536", with: #"65536" dc:creator="Nadia"#)
        let file = Data("ftypheic \(personal) picture \(shine) more \(both)\(short) end <x:xmpmeta cut off".utf8)
        XCTAssertEqual(PhotoNotes.texts(in: file).count, 3)
        let clean = PhotoNotes.withoutTexts(file)
        XCTAssertEqual(clean.count, file.count)
        XCTAssertNil(clean.range(of: Data("Nadia".utf8)))
        XCTAssertNotNil(clean.range(of: Data(shine.utf8)), "How bright it may shine isn’t a secret")
        XCTAssertEqual(PhotoNotes.texts(in: clean), [])
        XCTAssertEqual(PhotoNotes.withoutTexts(clean), clean)
        for word in ["ftypheic ", " picture ", " more ", " end <x:xmpmeta cut off"] { XCTAssertNotNil(clean.range(of: Data(word.utf8))) }
        for place in 0..<file.count { XCTAssertEqual(PhotoNotes.withoutTexts(file.prefix(place)).count, place) }
        for bad in [Data(), Data("Exif\0\0".utf8), Data([0xFF, 0xE1, 0xFF, 0xFF]) + Data("Exif\0\0".utf8)] { XCTAssertEqual(PhotoNotes.inJPEGs(bad), []) }
    }

    /// Not a picture anybody could look at, but with its parts in the right order.
    private func photo(_ notes: [(UInt8, String)]) -> [UInt8] {
        notes.reduce([0xFF, 0xD8] as [UInt8]) { jpeg, note in
            let text = Array(note.1.utf8), length = text.count + 2
            return jpeg + [0xFF, note.0, UInt8(length >> 8), UInt8(length & 0xFF)] + text
        } + [0xFF, 0xDB, 0, 4, 1, 2, 0xFF, 0xD9]
    }

    func testChecksum() {
        XCTAssertEqual(ZipArchive.checksum(of: Data("123456789".utf8)), 0xCBF4_3926)
    }

    func testMP3() throws {
        let original = try Data(contentsOf: folder.appendingPathComponent("song.mp3"))
        let music = try Data(contentsOf: folder.appendingPathComponent("music-only.mp3"))
        XCTAssertNotNil(original.range(of: Data("Nadia".utf8)))
        XCTAssertEqual(MP3Cleaner.clean(original), music, "The music itself changed")
        XCTAssertEqual(MP3Cleaner.clean(music), music)
        for short in [Data(), Data("ID3".utf8), Data("TAG".utf8), Data("ID3\u{4}\0\0\u{7f}\u{7f}\u{7f}\u{7f}x".utf8)] { _ = MP3Cleaner.clean(short) }
    }
}

/// Sums and formats that don't need an iPhone at all.
final class LogicTests: XCTestCase {
    func testSubnets() throws {
        let home = try XCTUnwrap(Subnet(address: "192.168.1.24", mask: "255.255.255.0"))
        XCTAssertEqual(home.neighbors.count, 253, "254 addresses, without this iPhone")
        XCTAssertEqual(home.neighbors.first, "192.168.1.1")
        XCTAssertEqual(home.neighbors.last, "192.168.1.254")
        XCTAssertFalse(home.neighbors.contains("192.168.1.24"))
        let office = try XCTUnwrap(Subnet(address: "10.20.30.40", mask: "255.0.0.0"))
        XCTAssertEqual(office.neighbors.count, 1_021, "Nobody waits for sixteen million addresses")
        XCTAssertTrue(office.neighbors.contains("10.20.28.1") && office.neighbors.contains("10.20.31.254"))
        XCTAssertEqual(Subnet(address: "10.0.0.1", mask: "255.255.255.255")?.neighbors, [])
        XCTAssertEqual(Subnet(address: "10.0.0.1", mask: "255.255.255.254")?.neighbors, [])
        for wrong in ["", "1.2.3", "1.2.3.4.5", "1.2.3.256", "a.b.c.d", "1..2.3", "1.2.3.4."] { XCTAssertNil(Subnet.number(wrong), wrong) }
        XCTAssertEqual(Subnet.text(0xC0A80118), "192.168.1.24")
    }

    func testPing() {
        let packet = Ping.request(identifier: 0x1234, number: 7)
        XCTAssertEqual(Ping.checksum(packet), 0, "The sum of a packet with the right checksum is zero")
        XCTAssertEqual(packet.prefix(2), [8, 0])
        var answer = packet
        answer[0] = 0
        XCTAssertTrue(Ping.isAnswer(answer))
        XCTAssertTrue(Ping.isAnswer([0x45] + [UInt8](repeating: 0, count: 19) + answer), "With the address label in front")
        XCTAssertFalse(Ping.isAnswer(packet), "Its own question")
        for short in [[], [0x45], [0, 0, 0], [0x4F] + [UInt8](repeating: 0, count: 30)] as [[UInt8]] { XCTAssertFalse(Ping.isAnswer(short)) }
    }

    func testSpeed() throws {
        var meter = SpeedMeter(warmUp: 1)
        XCTAssertNil(meter.speed)
        meter.add(bytes: 9_000_000, at: 0.1)
        XCTAssertNil(meter.speed)
        // A slow start, then exactly 100 megabits a second.
        meter.add(bytes: 0, at: 1)
        for tick in 1...40 { meter.add(bytes: 1_250_000, at: 1 + Double(tick) * 0.1) }
        XCTAssertEqual(try XCTUnwrap(meter.speed), 100, accuracy: 0.01)
        XCTAssertEqual([3.0, 1, 2].median, 2)
        XCTAssertEqual([4.0, 1, 2, 3].median, 2.5)
        XCTAssertNil([Double]().median)
        XCTAssertEqual(SpeedMeter.verdict(download: 242), "Fast enough for 4K video and games")
        XCTAssertEqual(SpeedMeter.verdict(download: 0.2), "Hardly usable")
    }

    func testBlockProfile() throws {
        for kind in BlockProfile.allCases {
            let profile = try XCTUnwrap(PropertyListSerialization.propertyList(from: kind.data(), format: nil) as? [String: Any])
            XCTAssertEqual(profile["PayloadType"] as? String, "Configuration")
            let content = try XCTUnwrap((profile["PayloadContent"] as? [[String: Any]])?.first)
            XCTAssertEqual(content["PayloadType"] as? String, "com.apple.dnsSettings.managed")
            let settings = try XCTUnwrap(content["DNSSettings"] as? [String: Any])
            XCTAssertEqual(settings["DNSProtocol"] as? String, "HTTPS")
            XCTAssertEqual((settings["ServerAddresses"] as? [String])?.count, 4)
            XCTAssertEqual(settings["ServerURL"] as? String, kind == .ads ? "https://dns.adguard-dns.com/dns-query" : "https://family.adguard-dns.com/dns-query")
        }
        let answer = BlockProfile.webAnswer(with: Data("abc".utf8))
        let text = String(decoding: answer, as: UTF8.self)
        XCTAssertTrue(text.hasPrefix("HTTP/1.1 200 OK\r\nContent-Type: application/x-apple-aspen-config\r\nContent-Length: 3\r\n"))
        XCTAssertTrue(text.hasSuffix("\r\n\r\nabc"))
    }

    func testKnowsWhetherAdsAreBlocked() {
        let apple = ["17.253.144.10"]
        XCTAssertEqual(BlockProfile.isBlocking(ordinary: apple, ads: [["0.0.0.0"], ["0.0.0.0", "::"], nil]), true)
        XCTAssertEqual(BlockProfile.isBlocking(ordinary: apple, ads: [["142.250.1.1"], ["142.250.1.2"], ["0.0.0.0"]]), false)
        XCTAssertNil(BlockProfile.isBlocking(ordinary: nil, ads: [nil, nil, nil]), "Offline isn’t blocked")
        XCTAssertNil(BlockProfile.isBlocking(ordinary: ["0.0.0.0"], ads: [["0.0.0.0"]]))
    }
}
