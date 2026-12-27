import XCTest

/// The sync folder's encryption. The two sample files are in the Android tests too: each app opens the other's.
final class FolderCipherTests: XCTestCase {
    private let text = "{\"device\":\"iPad 小米\"}"
    private let plain = "AQAAAQIDBAUGBwgJCgsMDQ4PAAECAwQFBgcICQoLybZOCKKPkzMtfY8pJS6Ui/ZLxV7ibkRm60eOymgpdQChkxtG8+OIBg=="
    private let locked = "AQEQERITFBUWFxgZGhscHR4fDA0ODxAREhMUFRYXOJ5m0kVdjsXR438R60B2l3CzHjB2Oh5XmVDluOHcKGatFi2+mrgFHQ=="

    func testOpensTheSampleFiles() {
        XCTAssertEqual(FolderCipher(password: nil).open(plain), text)
        XCTAssertEqual(FolderCipher(password: "密码 pässword").open(locked), text)
    }

    func testNothingCanBeReadInTheFile() throws {
        let cipher = FolderCipher(password: "one")
        let file = try cipher.seal(text)
        XCTAssertFalse(file.contains("iPad"))
        XCTAssertNotEqual(file, try cipher.seal(text))
        XCTAssertEqual(FolderCipher(password: "one").open(file), text)
    }

    func testAnotherPasswordIsLocked() throws {
        let file = try FolderCipher(password: "one").seal(text)
        for other in [FolderCipher(password: "two"), FolderCipher(password: nil)] {
            XCTAssertNil(other.open(file))
            XCTAssertTrue(other.isLocked(file))
        }
        XCTAssertTrue(FolderCipher(password: "one").isLocked(try FolderCipher(password: nil).seal(text)))
        XCTAssertFalse(FolderCipher(password: "one").isLocked(file))
    }

    func testADamagedOrForeignFileIsPassedOver() {
        let cipher = FolderCipher(password: nil)
        for file in ["", "{\"device\":\"x\"}", String(plain.prefix(40)), String(plain.dropLast(8)) + "AAAAAAA="] {
            XCTAssertNil(cipher.open(file))
            XCTAssertFalse(cipher.isLocked(file))
        }
    }
}
