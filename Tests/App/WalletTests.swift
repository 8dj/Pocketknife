import PassKit
import XCTest
@testable import Pocketknife

/// With certificates that belong to nobody. The Simulator can't say whether a real iPhone would trust one.
@MainActor
final class WalletTests: XCTestCase {
    private let keychain = WalletKeychain(service: "com.8dj.pocketknife.tests")

    override func tearDown() {
        keychain.delete()
        SecItemDelete([kSecClass: kSecClassGenericPassword, kSecAttrService: keychain.service] as CFDictionary)
    }

    private func picture(_ width: CGFloat, _ height: CGFloat, _ color: UIColor = .systemTeal) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { context in
            color.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    /// What Apple sends back for a request.
    private func answer(to request: Data, days: Double = 30) throws -> Data {
        let lines = String(decoding: request, as: UTF8.self).split(separator: "\n").filter { !$0.hasPrefix("-----") }.joined()
        let content = try XCTUnwrap(DER.first(in: try XCTUnwrap(Data(base64Encoded: lines)))?.parts?.first?.parts)
        func name(_ parts: [(String, String)]) -> Data {
            DER.value(DER.Kind.list, parts.map { DER.set([DER.list(DER.name($0.0), DER.value(DER.Kind.text, Data($0.1.utf8)))]) }.reduce(Data(), +))
        }
        let method = DER.list(DER.name("1.2.840.113549.1.1.11"), DER.nothing)
        return DER.list(
            DER.list(
                DER.value(DER.Kind.first, DER.number(2)), DER.number(7), method, name([("2.5.4.3", "Made-up relations")]),
                DER.list(DER.date(.now.addingTimeInterval(-86_400 * 60)), DER.date(.now.addingTimeInterval(86_400 * days))),
                name([("0.9.2342.19200300.100.1.1", "pass.com.example.cards"), ("2.5.4.11", "ABCDE12345")]), content[2].whole
            ), method, DER.bits(Data(count: 256))
        )
    }

    func testFromTheRequestToTheCertificate() throws {
        XCTAssertNil(keychain.load())
        let request = try keychain.request()
        XCTAssertTrue(String(decoding: request, as: UTF8.self).hasPrefix("-----BEGIN CERTIFICATE REQUEST-----\n"))
        XCTAssertEqual(try keychain.request(), request, "Asking again has to keep the key")

        XCTAssertThrowsError(try keychain.open(answer(to: request, days: -1))) { XCTAssertTrue("\($0)".hasPrefix("expired"), "\($0)") }
        let file = try answer(to: request)
        try keychain.save(try keychain.open(file))
        XCTAssertEqual(keychain.load()?.certificate.data, file)
        XCTAssertEqual(keychain.load()?.certificate.passType, "pass.com.example.cards")
        XCTAssertEqual(keychain.load()?.parent, WalletIdentity.apple, "Apple’s own certificate goes with it")

        // The key went with the certificate, so this one is new.
        let next = try keychain.request()
        XCTAssertNotEqual(next, request)
        XCTAssertThrowsError(try keychain.open(file)) { XCTAssertEqual($0 as? PassProblem, .otherKey) }
        XCTAssertNotNil(keychain.load(), "A wrong file must not take the good one away")
        keychain.delete()
        XCTAssertNil(keychain.load())
    }

    func testFilesWithAKey() throws {
        func file(_ name: String) throws -> Data { try Data(contentsOf: try XCTUnwrap(Bundle(for: Self.self).url(forResource: "made-up-\(name)", withExtension: "p12"))) }
        for (name, password) in [("old", "secret"), ("new", "secret"), ("curve", "")] {
            let identity: WalletIdentity
            do { identity = try keychain.open(file(name), password: password) } catch {
                print("WALLET \(name).p12: \(error)")
                XCTFail("\(name): \(error)")
                continue
            }
            XCTAssertEqual(identity.certificate.passType, "pass.com.example.cards", name)
            XCTAssertEqual(identity.certificate.end.timeIntervalSince1970, 2_568_648_709, accuracy: 86_400 * 2, name)
            try keychain.save(identity)
            let pass = try XCTUnwrap(keychain.load()).pass(description: PassFile.description(id: "1", certificate: identity.certificate, back: PassColor(red: 1, green: 2, blue: 3)), pictures: [:])
            XCTAssertEqual(try ZipArchive(pass).entries.map(\.name), ["manifest.json", "pass.json", "signature"], name)
        }
        XCTAssertThrowsError(try keychain.open(file("old"), password: "wrong")) { XCTAssertEqual($0 as? PassProblem, .wrongPassword) }
        XCTAssertThrowsError(try keychain.open(file("new"))) { XCTAssertEqual($0 as? PassProblem, .wrongPassword) }
        XCTAssertThrowsError(try keychain.open(file("app"), password: "secret")) { XCTAssertEqual($0 as? PassProblem, .otherKind("Apple Development: Zoe")) }
        for data in [Data(), Data("hello".utf8), Data([0x30, 3, 2, 1, 1]), try XCTUnwrap(picture(4, 4).pngData())] {
            XCTAssertThrowsError(try keychain.open(data)) { print("WALLET other file: \($0)"); XCTAssertNotEqual($0 as? PassProblem, .wrongPassword) }
        }
    }

    func testPictures() throws {
        let sizes = ["background@2x.png": (716, 896), "background@3x.png": (1074, 1344), "strip@2x.png": (750, 288), "strip@3x.png": (1125, 432), "icon@2x.png": (58, 58), "icon@3x.png": (87, 87)]
        for shape in [(1_600.0, 1_000.0), (1_000, 1_600), (50, 50), (4_000, 30), (1, 900)] {
            let pictures = PassPictures(picture(shape.0, shape.1))
            XCTAssertEqual(Set(pictures.files.keys), Set(sizes.keys))
            for (name, size) in sizes {
                let image = try XCTUnwrap(pictures.files[name].flatMap { UIImage(data: $0) }?.cgImage, name)
                XCTAssertEqual([image.width, image.height], [size.0, size.1], "\(name) for \(shape)")
            }
        }
        let red = PassPictures(picture(300, 200, .init(red: 1, green: 0, blue: 0, alpha: 1))).color
        XCTAssertEqual([red.red, red.green, red.blue], [255, 0, 0])
        print("WALLET pictures: \(PassPictures(picture(1_600, 1_000)).files.mapValues(\.count))")
    }

    /// For looking at it from outside, because another process draws this sheet. Tests/Tools/look-at-wallet.sh does that.
    func testTheSheet() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["WALLET_SHEET"] != nil, "Only when somebody looks")
        let identity = try WalletIdentity.madeUp()
        let window = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first)
        for (name, width, height) in [("wide", 1_600.0, 1_000.0), ("tall", 1_000, 1_500)] {
            // Red, green, blue and yellow corners with a white line around them show which part can be seen.
            let card = UIGraphicsImageRenderer(size: CGSize(width: width, height: height)).image { context in
                for (index, color) in [UIColor.red, .green, .blue, .yellow].enumerated() {
                    color.setFill()
                    context.fill(CGRect(x: index % 2 == 0 ? 0 : width / 2, y: index < 2 ? 0 : height / 2, width: width / 2, height: height / 2))
                }
                UIColor.white.setStroke()
                context.cgContext.stroke(CGRect(x: 20, y: 20, width: width - 40, height: height - 40), width: 40)
            }
            let pictures = PassPictures(card)
            let data = try identity.pass(description: PassFile.description(id: name, certificate: identity.certificate, back: pictures.color), pictures: pictures.files)
            let sheet = try XCTUnwrap(PKAddPassesViewController(pass: try PKPass(data: data)))
            window.rootViewController?.present(sheet, animated: false)
            print("WALLET SHEET \(name) is open")
            try await Task.sleep(for: .seconds(20))
            sheet.dismiss(animated: false)
            print("WALLET SHEET \(name) is closed")
            try await Task.sleep(for: .seconds(2))
        }
    }

    func testWalletTakesIt() async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let identity = try WalletIdentity.madeUp()
        let pictures = PassPictures(picture(1_600, 1_000))
        let data = try identity.pass(description: PassFile.description(id: "card 1", certificate: identity.certificate, back: pictures.color), pictures: pictures.files)
        print("WALLET pass: \(data.count) bytes, Wallet is there: \(WalletModel.isThere)")
        do {
            let pass = try PKPass(data: data)
            XCTAssertEqual(pass.serialNumber, "card 1")
            XCTAssertEqual(pass.passTypeIdentifier, "pass.com.8dj.pocketknife.test")
            XCTAssertEqual(pass.organizationName, "Pocketknife")
            print("WALLET took it: \(pass.localizedName) / \(pass.localizedDescription) / \(String(describing: pass.passURL)) / in Wallet: \(PKPassLibrary().containsPass(pass))")
        } catch {
            let problem = error as NSError
            print("WALLET refused: \(problem.domain) \(problem.code) \(problem.userInfo)")
            // Whatever it thinks of the certificate, the pass itself has to be fine.
            XCTAssertEqual(problem.code, 3)
        }
    }
}
