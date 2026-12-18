import CryptoKit
import Foundation

/// OAuth credential written by Claude Code. Its description never prints the token.
public struct ClaudeOAuthCredential: Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    public let accessToken: String
    public let expiresAt: Date?
    public let subscriptionType: String?
    public let rateLimitTier: String?

    public var isExpired: Bool {
        guard let expiresAt else { return false }
        return expiresAt <= Date()
    }

    public var description: String { "ClaudeOAuthCredential(subscription: \(subscriptionType ?? "?"), expired: \(isExpired), token: [REDACTED])" }
    public var debugDescription: String { description }

    /// Parses the JSON payload Claude Code stores (`{"claudeAiOauth": {...}}`).
    public static func parse(_ data: Data) -> ClaudeOAuthCredential? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let oauth = root["claudeAiOauth"] as? [String: Any],
              let token = oauth["accessToken"] as? String, !token.isEmpty else { return nil }
        var expires: Date?
        if let ms = oauth["expiresAt"] as? Double { expires = Date(timeIntervalSince1970: ms / 1000) }
        else if let ms = oauth["expiresAt"] as? Int { expires = Date(timeIntervalSince1970: Double(ms) / 1000) }
        return ClaudeOAuthCredential(
            accessToken: token, expiresAt: expires,
            subscriptionType: oauth["subscriptionType"] as? String,
            rateLimitTier: oauth["rateLimitTier"] as? String
        )
    }
}

/// Reads — never writes, never refreshes — the credential that Claude Code keeps for a config dir.
///
/// Refreshing would rotate the refresh token and could log the user out of Claude Code, so an
/// expired token is reported as `expiredToken` and the user is asked to open Claude Code.
public struct ClaudeCodeCredentialReader: Sendable {
    public static let baseService = "Claude Code-credentials"

    public init() {}

    /// Keychain service Claude Code uses for a config dir: the default dir uses the base name,
    /// custom `CLAUDE_CONFIG_DIR`s get an 8-hex-char SHA-256 suffix of the path.
    public static func keychainService(forConfigDir dir: String, isDefault: Bool) -> String {
        if isDefault { return baseService }
        let digest = SHA256.hash(data: Data(dir.utf8)).map { String(format: "%02x", $0) }.joined()
        return "\(baseService)-\(digest.prefix(8))"
    }

    public func read(service: String?, configDir: String?) async -> ClaudeOAuthCredential? {
        if let service, let data = await Self.readKeychainViaSecurityTool(service: service),
           let cred = ClaudeOAuthCredential.parse(data) {
            return cred
        }
        // Fallback used by Claude Code when the Keychain is unavailable.
        if let configDir {
            let url = URL(fileURLWithPath: configDir).appendingPathComponent(".credentials.json")
            if let data = try? Data(contentsOf: url), let cred = ClaudeOAuthCredential.parse(data) { return cred }
        }
        return nil
    }

    /// Uses `/usr/bin/security`, the same tool Claude Code uses to write the item, so the item's
    /// access list already trusts it and the user is not prompted on every refresh.
    private static func readKeychainViaSecurityTool(service: String) async -> Data? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
                p.arguments = ["find-generic-password", "-s", service, "-w"]
                let out = Pipe()
                p.standardOutput = out
                p.standardError = Pipe()
                do {
                    try p.run()
                    let data = out.fileHandleForReading.readDataToEndOfFile()
                    p.waitUntilExit()
                    guard p.terminationStatus == 0 else { continuation.resume(returning: nil); return }
                    let trimmed = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                    continuation.resume(returning: Data(trimmed.utf8))
                } catch {
                    continuation.resume(returning: nil)
                }
            }
        }
    }
}
