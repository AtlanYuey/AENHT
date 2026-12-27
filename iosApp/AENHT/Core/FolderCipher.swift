import CommonCrypto
import CryptoKit
import Foundation

/// What the sync folder's files are encrypted with (AES-256-GCM), the same in
/// both apps. Without a password the key is one every copy of the app has:
/// the files can't be read by looking at them, but any AENHT opens them.
///
/// A file is base64 of: format (1), whether a password is used (0/1), salt
/// (16), nonce (12), the encrypted text with its tag. The first two parts are
/// authenticated too.
final class FolderCipher: @unchecked Sendable {
    private static let format: UInt8 = 1
    private static let salt = 16
    private static let nonce = 12
    private static let header = 2 + salt

    private let password: String?
    private let flag: UInt8
    private let salt: Data
    private var keys: [Data: SymmetricKey] = [:]
    private let lock = NSLock()

    init(password: String?) {
        self.password = password.flatMap { $0.isEmpty ? nil : $0.precomposedStringWithCanonicalMapping }
        flag = self.password == nil ? 0 : 1
        salt = SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
    }

    /// Whether [file] is one this cipher can't open: with another password, or only one side uses one.
    func isLocked(_ file: String) -> Bool {
        guard let bytes = Self.decode(file) else { return false }
        return bytes[1] != flag || (password != nil && open(file) == nil)
    }

    func open(_ file: String) -> String? {
        guard let bytes = Self.decode(file), bytes[1] == flag else { return nil }
        let head = Data(bytes[..<Self.header])
        guard let key = key(Data(bytes[2..<Self.header])),
              let box = try? AES.GCM.SealedBox(combined: Data(bytes[Self.header...])),
              let text = try? AES.GCM.open(box, using: key, authenticating: head) else { return nil }
        return String(data: text, encoding: .utf8)
    }

    func seal(_ text: String) throws -> String {
        let head = Data([Self.format, flag]) + salt
        guard let key = key(salt), let box = try AES.GCM.seal(Data(text.utf8), using: key, authenticating: head).combined else {
            throw CocoaError(.fileWriteUnknown)
        }
        return (head + box).base64EncodedString()
    }

    private static func decode(_ file: String) -> [UInt8]? {
        guard let data = Data(base64Encoded: file.trimmingCharacters(in: .whitespacesAndNewlines)),
              data.count >= header + nonce + 16, data.first == format else { return nil }
        return [UInt8](data)
    }

    /// Slow on purpose with a password, so each is worked out once.
    private func key(_ salt: Data) -> SymmetricKey? {
        lock.lock()
        defer { lock.unlock() }
        if let key = keys[salt] { return key }
        let secret = Array((password ?? "AENHT").utf8).map { Int8(bitPattern: $0) }
        let saltBytes = [UInt8](salt)
        var out = [UInt8](repeating: 0, count: 32)
        let status = CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), secret, secret.count, saltBytes, saltBytes.count,
                                          CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), password == nil ? 1_000 : 300_000, &out, out.count)
        guard status == kCCSuccess else { return nil }
        let key = SymmetricKey(data: out)
        keys[salt] = key
        return key
    }
}
