import Foundation

/// Errors shared by all usage providers. Messages never include secrets.
public enum ProviderError: Error, Equatable, Sendable, LocalizedError {
    case noCredential
    case expiredToken
    case unauthorized
    case rateLimited(retryAfter: TimeInterval?)
    case network(String)
    case badResponse(Int)
    case decoding(String)
    case unsupported

    public var errorDescription: String? {
        switch self {
        case .noCredential: L("No credential found for this account.")
        case .expiredToken: L("The OAuth token has expired. Open Claude Code to renew it.")
        case .unauthorized: L("Credential rejected by the server.")
        case .rateLimited: L("Too many requests; retrying later.")
        case .network(let m): L("Network error: %@", m)
        case .badResponse(let code): L("Unexpected server response (HTTP %@).", "\(code)")
        case .decoding(let m): L("Unknown response format: %@", m)
        case .unsupported: L("This account type does not provide this data.")
        }
    }

    public var connectionStatus: ConnectionStatus {
        switch self {
        case .noCredential: .unavailable
        case .expiredToken: .expiredToken
        case .unauthorized: .authFailed
        case .rateLimited: .rateLimited
        case .network: .disconnected
        case .badResponse, .decoding, .unsupported: .unavailable
        }
    }
}

/// Subscription (Pro/Max/Team) usage: 5h session + weekly limits.
public protocol SubscriptionUsageProviding: Sendable {
    func fetchUsage(for account: Account) async throws -> SubscriptionUsage
}

/// API usage (tokens + cost). Never mixed with subscription limits.
public protocol APIUsageProviding: Sendable {
    func fetchUsage(for account: Account, days: Int) async throws -> APIUsage
}

/// Read-only discovery of local Claude Code configurations and sessions.
public protocol AccountDiscoveryProviding: Sendable {
    func discoverConfigs(extraDirs: [String]) async -> [DiscoveredConfig]
    func scanSessions(configDirs: [String]) async -> [ClaudeSession]
    func discoverTokenFiles() async -> [DiscoveredTokenFile]
}

/// Injectable time source for deterministic tests.
public protocol Clock: Sendable {
    var now: Date { get }
}

public struct SystemClock: Clock {
    public init() {}
    public var now: Date { Date() }
}
