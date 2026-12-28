import Foundation

/// The id this app is signed for, next to its bundle id. A copy signed again
/// by its user can have two different ones; iOS then gives it no folder.
enum AppSignature {
    enum Match: String {
        case same = "same id"
        case other = "other id"
        /// Signed for any id.
        case wildcard = "wildcard id"
        case unknown = "no signed id"
    }

    static let current: Match = match(signed: signedIdentifier(), bundle: Bundle.main.bundleIdentifier)

    /// [signed]: with its team, "TEAM.com.example.app".
    static func match(signed: String?, bundle: String?) -> Match {
        guard let signed, let bundle, let dot = signed.firstIndex(of: ".") else { return .unknown }
        let id = signed[signed.index(after: dot)...]
        if id.isEmpty { return .unknown }
        if id == bundle { return .same }
        return id.hasSuffix("*") ? .wildcard : .other
    }

    private static func signedIdentifier() -> String? {
        typealias Create = @convention(c) (CFAllocator?) -> Unmanaged<CFTypeRef>?
        typealias Copy = @convention(c) (CFTypeRef, CFString, UnsafeMutableRawPointer?) -> Unmanaged<CFTypeRef>?
        let everywhere = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
        guard let create = dlsym(everywhere, "SecTaskCreateFromSelf"), let copy = dlsym(everywhere, "SecTaskCopyValueForEntitlement"),
              let task = unsafeBitCast(create, to: Create.self)(nil)?.takeRetainedValue(),
              let value = unsafeBitCast(copy, to: Copy.self)(task, "application-identifier" as CFString, nil)?.takeRetainedValue()
        else { return nil }
        return value as? String
    }
}
