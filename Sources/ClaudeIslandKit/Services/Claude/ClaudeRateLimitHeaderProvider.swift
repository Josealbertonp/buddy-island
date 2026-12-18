import Foundation

/// Subscription usage read from the `anthropic-ratelimit-unified-*` response headers of a minimal
/// Messages API call (1 output token, Haiku) made with the account's OAuth token.
///
/// ⚠️ UNDOCUMENTED HEADERS — isolated on purpose. Approach taken from the team's `claude-usage`
/// zsh workflow. Unlike `/api/oauth/usage`, this is a *real* inference request: it costs a tiny
/// amount of the account's quota, so results are cached for at least `minInterval`.
/// Works with long-lived `claude setup-token` tokens, which may lack the profile scope.
public actor ClaudeRateLimitHeaderProvider: SubscriptionUsageProviding {
    public static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!
    static let model = "claude-haiku-5-5"

    private let http: HTTPClient
    private let tokens: TokenResolver
    private let minInterval: TimeInterval
    private var cache: [UUID: SubscriptionUsage] = [:]

    public init(http: HTTPClient = URLSessionHTTPClient(), tokens: TokenResolver = .init(), minInterval: TimeInterval = 60) {
        self.http = http
        self.tokens = tokens
        self.minInterval = minInterval
    }

    public func fetchUsage(for account: Account) async throws -> SubscriptionUsage {
        if let cached = cache[account.id], Date().timeIntervalSince(cached.fetchedAt) < minInterval { return cached }
        let token = try await tokens.token(for: account)

        let body: [String: Any] = [
            "model": Self.model,
            "max_tokens": 1,
            "system": "You are Claude Code, Anthropic's official CLI for Claude.",
            "messages": [["role": "user", "content": "hi"]],
        ]
        let response = try await http.post(Self.endpoint, headers: [
            "Authorization": "Bearer \(token)",
            "anthropic-beta": "oauth-2025-04-20",
            "anthropic-version": "2023-06-01",
            "content-type": "application/json",
            "User-Agent": "ClaudeIsland/1.0 (macOS)",
        ], body: try JSONSerialization.data(withJSONObject: body))

        switch response.status {
        case 401, 403: throw ProviderError.unauthorized
        default: break
        }
        // Rate-limit headers come back even on 429 (limit reached) — that is exactly when we need them.
        do {
            let usage = try Self.parse(headers: response.headers, fetchedAt: Date())
            cache[account.id] = usage
            return usage
        } catch {
            if response.status == 429 { throw ProviderError.rateLimited(retryAfter: response.headers["retry-after"].flatMap(TimeInterval.init)) }
            if response.status != 200 { throw ProviderError.badResponse(response.status) }
            throw error
        }
    }

    /// Parses `anthropic-ratelimit-unified-{5h,7d}-{utilization,reset}`. Utilization is 0–1, reset is epoch seconds.
    public static func parse(headers: [String: String], fetchedAt: Date) throws -> SubscriptionUsage {
        let h = Dictionary(uniqueKeysWithValues: headers.map { ($0.key.lowercased(), $0.value.trimmingCharacters(in: .whitespaces)) })
        var windows: [UsageWindow] = []
        for (key, kind) in [("5h", UsageWindowKind.session), ("7d", .weekly)] {
            guard let u = h["anthropic-ratelimit-unified-\(key)-utilization"].flatMap(Double.init) else { continue }
            let reset = h["anthropic-ratelimit-unified-\(key)-reset"].flatMap(Double.init).map { Date(timeIntervalSince1970: $0) }
            windows.append(UsageWindow(kind: kind, utilization: u, resetsAt: reset))
        }
        guard !windows.isEmpty else { throw ProviderError.decoding("no anthropic-ratelimit-unified-* headers") }
        return SubscriptionUsage(fetchedAt: fetchedAt, windows: windows)
    }
}

/// Resolves the OAuth token for an account. Tokens are only held in memory for the request.
public struct TokenResolver: Sendable {
    private let credentials: ClaudeCodeCredentialReader
    public init(credentials: ClaudeCodeCredentialReader = .init()) { self.credentials = credentials }

    public func token(for account: Account) async throws -> String {
        switch account.auth {
        case .tokenFile:
            guard let path = account.tokenFile,
                  let raw = try? String(contentsOfFile: path, encoding: .utf8) else { throw ProviderError.noCredential }
            let token = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !token.isEmpty else { throw ProviderError.noCredential }
            return token
        case .claudeCodeOAuth:
            guard let cred = await credentials.read(service: account.keychainService, configDir: account.configDir) else {
                throw ProviderError.noCredential
            }
            if cred.isExpired { throw ProviderError.expiredToken }
            return cred.accessToken
        case .adminAPIKey, .localFiles, .none:
            throw ProviderError.unsupported
        }
    }
}

/// Chooses the data source per account:
/// - Claude Code login → free `/api/oauth/usage`; falls back to rate-limit headers if that endpoint
///   stops answering in the expected format (but not on auth failures).
/// - `.token` file → rate-limit headers.
public struct RoutingSubscriptionProvider: SubscriptionUsageProviding {
    private let oauthUsage: SubscriptionUsageProviding
    private let headers: SubscriptionUsageProviding

    public init(oauthUsage: SubscriptionUsageProviding = ClaudeSubscriptionProvider(),
                headers: SubscriptionUsageProviding = ClaudeRateLimitHeaderProvider()) {
        self.oauthUsage = oauthUsage
        self.headers = headers
    }

    public func fetchUsage(for account: Account) async throws -> SubscriptionUsage {
        if account.aiTool == .codex { return try await CodexUsageProvider().fetchUsage(for: account) }
        switch account.auth {
        case .tokenFile:
            return try await headers.fetchUsage(for: account)
        case .claudeCodeOAuth:
            do {
                return try await oauthUsage.fetchUsage(for: account)
            } catch let e as ProviderError {
                switch e {
                // Endpoint changed or is throttling us → read the same limits from response headers.
                case .badResponse, .decoding, .rateLimited: return try await headers.fetchUsage(for: account)
                default: throw e
                }
            }
        default:
            throw ProviderError.unsupported
        }
    }
}
