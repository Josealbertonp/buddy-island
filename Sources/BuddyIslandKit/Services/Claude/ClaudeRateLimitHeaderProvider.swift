import Foundation

/// Where Claude subscription limits come from.
public enum ClaudeUsageSource: String, Codable, CaseIterable, Sendable {
    /// Official: Claude Code hands the limits to its status-line command. No token is read. (Default.)
    case statusLine
    /// Unofficial: reads Claude Code's OAuth login token and calls the usage endpoint. Anthropic's
    /// terms reserve subscription credentials for Anthropic's own apps, so this is opt-in.
    case loginToken

    /// Set by the app from settings (read from provider tasks).
    nonisolated(unsafe) public static var current: ClaudeUsageSource = .statusLine
}

/// Chooses the data source per account.
/// - Claude accounts: status line (default) or, if the user opted in, the login-token usage endpoint.
/// - Codex: its local session files.
/// - `.token` files (setup-token): no compliant way to read their limits, so usage is unavailable.
public struct RoutingSubscriptionProvider: SubscriptionUsageProviding {
    private let statusLine: SubscriptionUsageProviding
    private let loginToken: SubscriptionUsageProviding
    private let source: @Sendable () -> ClaudeUsageSource

    public init(statusLine: SubscriptionUsageProviding = ClaudeStatusLineUsageProvider(),
                loginToken: SubscriptionUsageProviding = ClaudeSubscriptionProvider(),
                source: @escaping @Sendable () -> ClaudeUsageSource = { ClaudeUsageSource.current }) {
        self.statusLine = statusLine
        self.loginToken = loginToken
        self.source = source
    }

    public func fetchUsage(for account: Account) async throws -> SubscriptionUsage {
        if account.aiTool == .codex { return try await CodexUsageProvider().fetchUsage(for: account) }
        switch account.auth {
        case .claudeCodeOAuth:
            return try await (source() == .loginToken ? loginToken : statusLine).fetchUsage(for: account)
        case .tokenFile:
            throw ProviderError.decoding(L("Limits of .token accounts can't be read within Anthropic's terms."))
        default:
            throw ProviderError.unsupported
        }
    }
}
