import CryptoKit
import Foundation

/// Names of the Keychain items where Claude Code keeps its login, one per config dir.
/// Used only to tell which Claude Code accounts exist on this Mac: the items are never read.
public enum ClaudeCodeKeychain {
    public static let baseService = "Claude Code-credentials"

    /// The default dir uses the base name; custom `CLAUDE_CONFIG_DIR`s get an 8-hex-char
    /// SHA-256 suffix of the path.
    public static func service(forConfigDir dir: String, isDefault: Bool) -> String {
        if isDefault { return baseService }
        let digest = SHA256.hash(data: Data(dir.utf8)).map { String(format: "%02x", $0) }.joined()
        return "\(baseService)-\(digest.prefix(8))"
    }
}
