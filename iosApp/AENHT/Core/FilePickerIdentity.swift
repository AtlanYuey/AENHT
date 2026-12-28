import Foundation
import UIKit

/// The system hands a picked file or folder to the app named in the
/// picker's configuration, which is the bundle id. An installed app can be
/// signed for another id than its bundle id: then nothing is handed over
/// (Open does nothing). The pickers name the id the app is signed for instead.
enum FilePickerIdentity {
    /// Before the first picker; does nothing when both ids are the same. Returns
    /// what was found, for the log (never the ids).
    @MainActor static func apply() -> String {
        guard let signed = signedIdentifier() else { return "no signed id" }
        guard signed != Bundle.main.bundleIdentifier else { return "same id" }
        let kind = signed.hasSuffix("*") ? "wildcard id" : "other id"
        return use(signed) ? kind : kind + ", not set"
    }

    /// Names [identifier] in every picker from now on. False when the system has no such setting.
    @discardableResult
    @MainActor static func use(_ identifier: String) -> Bool {
        let setter = NSSelectorFromString("setHostIdentifier:")
        guard let configuration = configurationClass(), let method = class_getInstanceMethod(configuration, setter) else { return false }
        typealias Setter = @convention(c) (AnyObject, Selector, NSString?) -> Void
        let original = unsafeBitCast(method_getImplementation(method), to: Setter.self)
        let replacement: @convention(block) (AnyObject, NSString?) -> Void = { picker, _ in
            original(picker, setter, identifier as NSString)
        }
        method_setImplementation(method, imp_implementationWithBlock(replacement))
        return true
    }

    @MainActor static func configurationClass() -> AnyClass? {
        if let found = NSClassFromString("DOCConfiguration") { return found }
        // Loaded with the first picker otherwise.
        for folder in ["PrivateFrameworks", "Frameworks"] {
            dlopen("/System/Library/\(folder)/DocumentManager.framework/DocumentManager", RTLD_LAZY)
            if let found = NSClassFromString("DOCConfiguration") { return found }
        }
        return nil
    }

    /// The id in this app's signature, without the team; nil when it has none.
    static func signedIdentifier() -> String? {
        typealias Create = @convention(c) (CFAllocator?) -> Unmanaged<CFTypeRef>?
        typealias Copy = @convention(c) (CFTypeRef, CFString, UnsafeMutableRawPointer?) -> Unmanaged<CFTypeRef>?
        let everywhere = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
        guard let create = dlsym(everywhere, "SecTaskCreateFromSelf"), let copy = dlsym(everywhere, "SecTaskCopyValueForEntitlement"),
              let task = unsafeBitCast(create, to: Create.self)(nil)?.takeRetainedValue(),
              let value = unsafeBitCast(copy, to: Copy.self)(task, "application-identifier" as CFString, nil)?.takeRetainedValue()
        else { return nil }
        return (value as? String).flatMap(identifier(of:))
    }

    /// "TEAM.com.example.app" → "com.example.app"; one signed for any id ("TEAM.*") is known by "*".
    static func identifier(of applicationIdentifier: String) -> String? {
        guard let dot = applicationIdentifier.firstIndex(of: ".") else { return nil }
        let id = String(applicationIdentifier[applicationIdentifier.index(after: dot)...])
        return id.isEmpty ? nil : id
    }
}
