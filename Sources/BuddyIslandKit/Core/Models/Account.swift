import Foundation

/// Plan / product family of a Claude account.
public enum AccountKind: String, Codable, CaseIterable, Sendable {
    case free, pro, max, team, enterprise, api, chatgpt, cursor, unknown

    public var displayName: String {
        switch self {
        case .free: "Claude Free"
        case .pro: "Claude Pro"
        case .max: "Claude Max"
        case .team: "Claude Team"
        case .enterprise: "Claude Enterprise"
        case .api: "Claude API"
        case .chatgpt: "ChatGPT"
        case .cursor: "Cursor"
        case .unknown: L("Unknown")
        }
    }

    /// Subscription plans have 5h session + weekly limits; API accounts have token/cost usage.
    public var isSubscription: Bool { self != .api }

    /// Best-effort inference from the (non-secret) fields Claude Code stores in its profile.
    public static func infer(organizationType: String?, seatTier: String?, rateLimitTier: String?, subscriptionType: String?) -> AccountKind {
        let haystack = [subscriptionType, organizationType, seatTier, rateLimitTier]
            .compactMap { $0?.lowercased() }
            .joined(separator: " ")
        if haystack.contains("enterprise") { return .enterprise }
        if haystack.contains("team") { return .team }
        if haystack.contains("max") { return .max }
        if haystack.contains("pro") { return .pro }
        if haystack.contains("free") { return .free }
        return .unknown
    }
}

/// How Buddy Island authenticates to read usage for an account.
public enum AuthMethod: String, Codable, CaseIterable, Sendable {
    /// Reads the OAuth credential that Claude Code stored (read-only, never refreshed by us).
    case claudeCodeOAuth
    /// Long-lived token from `claude setup-token`, kept by the user in `~/.config/claude/<name>.token`.
    case tokenFile
    /// Usage read from the tool's own local files (e.g. Codex rollouts) — no credentials involved.
    case localFiles
    /// Admin API key stored in Buddy Island's own Keychain item (API usage & cost).
    case adminAPIKey
    /// No credential: the account is tracked but usage is unavailable.
    case none

    public var displayName: String {
        switch self {
        case .claudeCodeOAuth: L("Claude Code OAuth")
        case .tokenFile: L(".token file (setup-token)")
        case .localFiles: L("Local session files")
        case .adminAPIKey: "Admin API Key"
        case .none: L("No credential")
        }
    }
}

public enum ConnectionStatus: String, Codable, Sendable {
    case unknown, connected, refreshing, expiredToken, authFailed, disconnected, rateLimited, unavailable, disabled

    public var displayName: String {
        switch self {
        case .unknown: L("Waiting")
        case .connected: L("Connected")
        case .refreshing: L("Refreshing")
        case .expiredToken: L("Token expired")
        case .authFailed: L("Authentication failed")
        case .disconnected: L("Disconnected")
        case .rateLimited: L("Rate limited")
        case .unavailable: L("Unavailable")
        case .disabled: L("Monitoring off")
        }
    }

    public var isProblem: Bool {
        switch self {
        case .expiredToken, .authFailed, .disconnected: true
        default: false
        }
    }
}

/// A Claude account registered in Buddy Island. Never contains secrets.
public struct Account: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var email: String?
    public var kind: AccountKind
    public var auth: AuthMethod
    /// Claude Code config directory this account came from (e.g. ~/.claude).
    public var configDir: String?
    /// Keychain service name of the Claude Code credential (attributes only).
    public var keychainService: String?
    /// Path of a `<name>.token` file (auth == .tokenFile). Only the path is stored, never the token.
    public var tokenFile: String?
    /// Claude account UUID, used to de-duplicate discovery results.
    public var accountUUID: String?
    public var organizationName: String?
    public var isMonitored: Bool
    public var isPrimary: Bool
    public var createdAt: Date
    /// AI tool of this account; `nil` (older saved accounts) means Claude.
    public var tool: AITool?
    public var aiTool: AITool { tool ?? .claude }

    public init(
        id: UUID = UUID(), name: String, email: String? = nil, kind: AccountKind = .unknown,
        auth: AuthMethod = .none, configDir: String? = nil, keychainService: String? = nil,
        tokenFile: String? = nil, accountUUID: String? = nil, organizationName: String? = nil,
        isMonitored: Bool = true, isPrimary: Bool = false, createdAt: Date = Date(), tool: AITool? = nil
    ) {
        self.id = id; self.name = name; self.email = email; self.kind = kind; self.auth = auth
        self.configDir = configDir; self.keychainService = keychainService; self.tokenFile = tokenFile; self.accountUUID = accountUUID
        self.organizationName = organizationName; self.isMonitored = isMonitored
        self.isPrimary = isPrimary; self.createdAt = createdAt
        self.tool = tool
    }
}
