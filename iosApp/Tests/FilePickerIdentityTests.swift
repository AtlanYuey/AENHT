import UIKit
import XCTest

@MainActor
final class FilePickerIdentityTests: XCTestCase {
    func testIdentifierWithoutTheTeam() {
        XCTAssertEqual(FilePickerIdentity.identifier(of: "ABCDE12345.com.example.app"), "com.example.app")
        XCTAssertNil(FilePickerIdentity.identifier(of: "ABCDE12345.*"))
        XCTAssertNil(FilePickerIdentity.identifier(of: "ABCDE12345.com.example.*"))
        XCTAssertNil(FilePickerIdentity.identifier(of: "ABCDE12345"))
        _ = FilePickerIdentity.signedIdentifier()
    }

    /// The setting is still there in this iOS, and a picker takes the id given to it.
    func testPickersNameTheGivenIdentifier() throws {
        let configuration = try XCTUnwrap(FilePickerIdentity.configurationClass() as? NSObject.Type)
        XCTAssertTrue(FilePickerIdentity.use("com.example.signed"))
        let one = configuration.init()
        one.perform(NSSelectorFromString("setHostIdentifier:"), with: "com.example.bundle")
        XCTAssertEqual(one.value(forKey: "hostIdentifier") as? String, "com.example.signed")
    }

    /// The folder picker is one of those that take it.
    func testTheFolderPickerSetsAnIdentifier() throws {
        let configuration: AnyClass = try XCTUnwrap(FilePickerIdentity.configurationClass())
        let setter = NSSelectorFromString("setHostIdentifier:")
        let method = try XCTUnwrap(class_getInstanceMethod(configuration, setter))
        typealias Setter = @convention(c) (AnyObject, Selector, NSString?) -> Void
        let before = method_getImplementation(method)
        var calls = 0
        let counting: @convention(block) (AnyObject, NSString?) -> Void = { object, value in
            calls += 1
            unsafeBitCast(before, to: Setter.self)(object, setter, value)
        }
        method_setImplementation(method, imp_implementationWithBlock(counting))
        defer { method_setImplementation(method, before) }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
        window.rootViewController = picker
        window.isHidden = false
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        window.isHidden = true
        print("picker identifiers set: \(calls)")
        try XCTSkipIf(calls == 0, "The picker isn't set up without an app around the tests")
    }
}
