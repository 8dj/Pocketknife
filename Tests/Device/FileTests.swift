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
