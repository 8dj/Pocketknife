import Foundation
import XCTest

/// Makes passes with a made-up Apple, and lets OpenSSL judge them.
final class PassTests: XCTestCase {
    private static let folder = FileManager.default.temporaryDirectory.appendingPathComponent("passes-\(UUID().uuidString)")
    private var folder: URL { Self.folder }

    /// Runs OpenSSL or another program in the folder with the made-up certificates.
    @discardableResult
    private func run(_ program: String, _ arguments: String..., input: Data = Data(), file: StaticString = #filePath, line: UInt = #line) -> Data {
        let process = Process(), output = Pipe(), entry = Pipe(), problems = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = [program] + arguments
        process.currentDirectoryURL = folder
        process.standardInput = entry
        process.standardOutput = output
        process.standardError = problems
        try! process.run()
        DispatchQueue.global().async {
            try? entry.fileHandleForWriting.write(contentsOf: input)
            try? entry.fileHandleForWriting.close()
        }
        let answer = output.fileHandleForReading.readDataToEndOfFile()
        let words = String(decoding: problems.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0, "\(program) \(arguments.joined(separator: " "))\n\(words)", file: file, line: line)
        return answer
    }

    private func read(_ name: String) -> Data { try! Data(contentsOf: folder.appendingPathComponent(name)) }

    override func setUp() {
        guard !FileManager.default.fileExists(atPath: folder.path) else { return }
        try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        run("bash", "-euc", """
        root() { openssl req -x509 -newkey rsa:2048 -nodes -keyout root.key -out root.pem -days 3650 -subj "/CN=Made-up root" ; }
        sign() { openssl x509 -req -in $1.csr -CA $2.pem -CAkey $2.key -out $1.pem -days $3 -extfile <(echo "$4") -set_serial $5; openssl x509 -in $1.pem -outform DER -out $1.cer; }
        root
        openssl req -newkey rsa:2048 -nodes -keyout middle.key -out middle.csr -subj "/C=US/O=Made-up/OU=G4/CN=Made-up relations"
        sign middle root 3000 "basicConstraints=critical,CA:TRUE" 0x13DC77955271E53DC632E8CCFFE521F3CCC5CED2
        leaf() { openssl req -newkey $2 -nodes -keyout $1.key -out $1.csr -utf8 -subj "$3"; }
        pass="/UID=pass.com.example.cards/CN=Pass Type ID: pass.com.example.cards/OU=ABCDE12345/O=Zoé Example/C=CA"
        leaf pass rsa:2048 "$pass"; sign pass middle 365 "extendedKeyUsage=1.2.840.113635.100.4.14" 0x8F00000000000001
        leaf curve "ec -pkeyopt ec_paramgen_curve:P-256" "$pass"; sign curve middle 365 "extendedKeyUsage=1.2.840.113635.100.4.14" 0x7F
        leaf app rsa:2048 "/UID=ABC123/CN=Apple Development: Zoé/OU=ABCDE12345/C=CA"; sign app middle 365 "keyUsage=digitalSignature" 5
        openssl rsa -in pass.key -RSAPublicKey_out -outform DER -out pass.public
        """)
    }

    private func tools(_ key: String) -> PassFile.Tools {
        PassFile.Tools(
            listing: { self.run("openssl", "dgst", "-sha1", "-binary", input: $0) },
            digest: { self.run("openssl", "dgst", "-sha256", "-binary", input: $0) },
            sign: { self.run("openssl", "dgst", "-sha256", "-sign", "\(key).key", input: $0) },
            isElliptic: key == "curve"
        )
    }

    func testReadingACertificate() throws {
        for name in ["pass.cer", "pass.pem", "curve.cer"] {
            let certificate = try PassCertificate(file: read(name))
            XCTAssertEqual(certificate.passType, "pass.com.example.cards", name)
            XCTAssertEqual(certificate.team, "ABCDE12345", name)
            XCTAssertEqual(certificate.end.timeIntervalSinceNow, 365 * 86_400, accuracy: 600, name)
            XCTAssertNoThrow(try certificate.check())
            XCTAssertThrowsError(try certificate.check(at: .now.addingTimeInterval(366 * 86_400))) { XCTAssertEqual($0 as? PassProblem, .expired(certificate.end)) }
        }
        XCTAssertEqual(try PassCertificate(file: read("pass.cer")), try PassCertificate(file: read("pass.pem")))
        XCTAssertEqual(try PassCertificate(file: read("pass.cer")).publicKey, PassRequest.publicKey(from: read("pass.public")))
    }

    func testOtherFiles() {
        XCTAssertThrowsError(try PassCertificate(file: read("app.cer"))) { XCTAssertEqual($0 as? PassProblem, .otherKind("Apple Development: Zoé")) }
        XCTAssertThrowsError(try PassCertificate(file: read("middle.cer"))) { XCTAssertEqual($0 as? PassProblem, .otherKind("Made-up relations")) }
        for file in [Data(), Data("hello".utf8), read("pass.key"), read("pass.csr"), read("pass.public"), Data([0x30, 0x80]), Data([0x30, 0x84, 0xFF, 0xFF, 0xFF, 0xFF, 1]), Data([0x1F]), read("pass.cer").dropLast(), read("pass.cer") + [0]] {
            XCTAssertThrowsError(try PassCertificate(file: file)) { XCTAssertEqual($0 as? PassProblem, .noCertificate) }
        }
    }

    /// Nobody can crash the app with a broken file.
    func testBrokenCertificates() {
        let good = [UInt8](read("pass.cer"))
        var random = SystemRandomNumberGenerator()
        for _ in 0..<20_000 {
            var bytes = good
            for _ in 0..<Int.random(in: 1...4, using: &random) { bytes[Int.random(in: 0..<min(420, bytes.count), using: &random)] = UInt8.random(in: 0...255, using: &random) }
            if Bool.random(using: &random) { bytes.removeLast(Int.random(in: 0..<bytes.count, using: &random)) }
            _ = try? PassCertificate(file: Data(bytes))
        }
    }

    func testTheRequest() throws {
        let file = PassRequest.file(for: read("pass.public")) { self.run("openssl", "dgst", "-sha256", "-sign", "pass.key", input: $0) }
        try file.write(to: folder.appendingPathComponent("request.csr"))
        // This checks the signature with the key that is inside.
        run("openssl", "req", "-in", "request.csr", "-verify", "-noout")
        let words = String(decoding: run("openssl", "req", "-in", "request.csr", "-noout", "-text"), as: UTF8.self)
        // Versions of OpenSSL put their spaces in different places.
        let dense = words.replacingOccurrences(of: " ", with: "")
        for part in ["Subject:CN=Pocketknife\n", "Public-Key:(2048bit)", "sha256WithRSAEncryption"] { XCTAssertTrue(dense.contains(part), "\(part) isn’t in\n\(words)") }
        // And this is what Apple does with it.
        run("openssl", "x509", "-req", "-in", "request.csr", "-CA", "middle.pem", "-CAkey", "middle.key", "-out", "answer.pem", "-days", "30", "-set_serial", "9", "-subj", "/UID=pass.a.b/OU=TEAM")
        XCTAssertEqual(try PassCertificate(file: read("answer.pem")).publicKey, PassRequest.publicKey(from: read("pass.public")))
    }

    func testAPass() throws {
        for key in ["pass", "curve"] {
            let certificate = try PassCertificate(file: read("\(key).cer"))
            let description = PassFile.description(id: "card 1", certificate: certificate, back: PassColor(red: 250, green: 240, blue: 10))
            let date = Date(timeIntervalSince1970: 1_798_000_000)
            let pass = try PassFile(certificate: certificate, parent: read("middle.cer"), tools: tools(key))
                .make(description: description, pictures: ["icon@2x.png": Data("icon".utf8), "background@3x.png": Data(repeating: 7, count: 300_000)], at: date)
            try pass.write(to: folder.appendingPathComponent("\(key).pkpass"))
            run("bash", "-euc", "rm -rf out && mkdir out && cd out && unzip -q ../\(key).pkpass && unzip -tq ../\(key).pkpass")

            // OpenSSL follows it up to the root, and only the right list passes.
            run("openssl", "cms", "-verify", "-binary", "-inform", "DER", "-in", "out/signature", "-content", "out/manifest.json", "-CAfile", "root.pem", "-purpose", "any", "-out", "checked")
            XCTAssertEqual(read("checked"), read("out/manifest.json"))
            run("bash", "-euc", "sed 's/icon/ikon/' out/manifest.json > wrong.json; ! openssl cms -verify -binary -inform DER -in out/signature -content wrong.json -CAfile root.pem -purpose any -out /dev/null 2>/dev/null")
            let words = String(decoding: run("openssl", "cms", "-cmsout", "-print", "-inform", "DER", "-in", "out/signature"), as: UTF8.self)
            XCTAssertTrue(words.contains("UTCTIME:Dec 23 04:26:40 2026 GMT"), words)
            XCTAssertTrue(words.contains("eContent: <ABSENT>"), "The list isn’t inside the signature")

            let list = try XCTUnwrap(JSONSerialization.jsonObject(with: read("out/manifest.json")) as? [String: String])
            XCTAssertEqual(Set(list.keys), ["pass.json", "icon@2x.png", "background@3x.png"])
            for (name, sum) in list { XCTAssertTrue(String(decoding: run("sha1sum", "out/\(name)"), as: UTF8.self).hasPrefix(sum), name) }
            let content = try XCTUnwrap(JSONSerialization.jsonObject(with: read("out/pass.json")) as? [String: Any])
            XCTAssertEqual(content["passTypeIdentifier"] as? String, "pass.com.example.cards")
            XCTAssertEqual(content["teamIdentifier"] as? String, "ABCDE12345")
            XCTAssertEqual(content["serialNumber"] as? String, "card 1")
            XCTAssertEqual(content["foregroundColor"] as? String, "rgb(0,0,0)")
            XCTAssertNotNil(content["posterGeneric"])
        }
    }

    func testNumbersInNames() {
        XCTAssertEqual(DER.name("1.2.840.113549.1.1.11"), Data([6, 9, 0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 1, 1, 0x0B]))
        XCTAssertEqual(DER.name("2.16.840.1.101.3.4.2.1"), Data([6, 9, 0x60, 0x86, 0x48, 1, 0x65, 3, 4, 2, 1]))
        XCTAssertEqual(DER.number(0x8F), Data([2, 2, 0, 0x8F]))
        for count in [0, 1, 127, 128, 255, 256, 70_000] {
            let value = DER.value(4, Data(repeating: 1, count: count))
            XCTAssertEqual(DER.first(in: value)?.content.count, count)
            XCTAssertEqual(DER.values(in: value + value)?.count, 2)
        }
        for (text, kind, seconds) in [("491231235959Z", UInt8(0x17), 2_524_607_999.0), ("500101000000Z", 0x17, -631_152_000), ("20500101000000Z", 0x18, 2_524_608_000)] {
            XCTAssertEqual(DER.first(in: DER.value(kind, Data(text.utf8))).flatMap { DER.date(from: $0) }, Date(timeIntervalSince1970: seconds), text)
        }
    }
}
