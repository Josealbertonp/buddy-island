import Foundation

/// Chooses the data source per account. No login token is ever read.
/// - Claude accounts: Claude Code's status line (see `ClaudeStatusLine`).
/// - Codex: its local session files.
/// - Cursor / Grok CLI: no local limits, so usage is unavailable (its agents still show).
/// - `.token` files (setup-token): no compliant way to read their limits, so usage is unavailable.
public struct RoutingSubscriptionProvider: SubscriptionUsageProviding {
    private let statusLine: SubscriptionUsageProviding

    public init(statusLine: SubscriptionUsageProviding = ClaudeStatusLineUsageProvider()) {
        self.statusLine = statusLine
    }

    public func fetchUsage(for account: Account) async throws -> SubscriptionUsage {
        if account.aiTool == .codex { return try await CodexUsageProvider().fetchUsage(for: account) }
        if account.aiTool == .cursor {
            throw ProviderError.decoding(L("Cursor doesn't keep usage limits on your Mac, so only its agents are shown."))
        }
        switch account.auth {
        case .claudeCodeOAuth:
            return try await statusLine.fetchUsage(for: account)
        case .tokenFile:
            throw ProviderError.decoding(L("Limits of .token accounts can't be read within Anthropic's terms."))
        default:
            throw ProviderError.unsupported
        }
    }
}
