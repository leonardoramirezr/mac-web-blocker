import CryptoKit
import Foundation

public enum FileDigest {
    /// Hex encoded SHA-256 of a file, or `nil` if it cannot be read.
    public static func sha256(ofFileAt path: String) -> String? {
        guard let data = FileManager.default.contents(atPath: path) else { return nil }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
