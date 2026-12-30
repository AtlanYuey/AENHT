import XCTest

final class AppSignatureTests: XCTestCase {
    func testSignedAndBundleIds() {
        let app = "com.example.app"
        XCTAssertEqual(AppSignature.match(signed: "ABCDE12345.com.example.app", bundle: app), .same)
        XCTAssertEqual(AppSignature.match(signed: "ABCDE12345.com.example.other", bundle: app), .other)
        XCTAssertEqual(AppSignature.match(signed: "ABCDE12345.com.example", bundle: app), .other)
        XCTAssertEqual(AppSignature.match(signed: "ABCDE12345.*", bundle: app), .wildcard)
        XCTAssertEqual(AppSignature.match(signed: "ABCDE12345.com.example.*", bundle: app), .wildcard)
        XCTAssertEqual(AppSignature.match(signed: "ABCDE12345", bundle: app), .unknown)
        XCTAssertEqual(AppSignature.match(signed: "ABCDE12345.", bundle: app), .unknown)
        XCTAssertEqual(AppSignature.match(signed: nil, bundle: app), .unknown)
    }
}
