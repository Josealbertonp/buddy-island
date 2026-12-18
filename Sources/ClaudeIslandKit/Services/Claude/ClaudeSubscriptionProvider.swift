import Foundation

/// Subscription usage (5h session + weekly limits) for Pro/Max/Team/Enterprise accounts.
///
/// ⚠️ UNDOCUMENTED ENDPOINT — isolated on purpose.
/// Anthropic does not publish an official API for subscription limits. This provider calls
/// `GET https://api.anthropic.com/api/oauth/usage`, the endpoint Claude Code's `/usage`
/// screen relies on, with the OAuth token Claude Code already stored on this Mac.
/// It may change or disappear without notice; every failure maps to an "unavailable" state
/// and nothing is ever simulated. See DEVELOPMENT.md → "Providers".
public struct ClaudeSubscriptionProvider: SubscriptionUsageProviding {
    public static let endpoint = URL(string: "https://api.anthropic.com/api/oauth/usage")!

    private let http: HTTPClient
    private let credentials: ClaudeCodeCredentialReader

    public init(http: HTTPClient = URLSessionHTTPClient(), credentials: ClaudeCodeCredentialReader = .init()) {
        self.http = http
        self.credentials = credentials
    }

    public func fetchUsage(for account: Account) async throws -> SubscriptionUsage {
        guard account.auth == .claudeCodeOAuth else { throw ProviderError.unsupported }
        guard let cred = await credentials.read(service: account.keychainService, configDir: account.configDir) else {
            throw ProviderError.noCredential
        }
        if cred.isExpired { throw ProviderError.expiredToken }

        let response = try await http.get(Self.endpoint, headers: [
            "Authorization": "Bearer \(cred.accessToken)",
            "anthropic-beta": "oauth-2025-04-20",
            "Accept": "application/json",
            "User-Agent": "ClaudeIsland/1.0 (macOS)",
        ])
        switch response.status {
        case 200: return try Self.parse(response.body, fetchedAt: Date())
        case 401, 403: throw ProviderError.unauthorized
        case 429: throw ProviderError.rateLimited(retryAfter: response.headers["retry-after"].flatMap(TimeInterval.init))
        default: throw ProviderError.badResponse(response.status)
        }
    }

    /// Parses `{ "five_hour": {"utilization": 12.0, "resets_at": "..."}, "seven_day": {...}, ... }`.
    /// Utilization is a percentage (0–100). Unknown keys with the same shape are kept as extra windows.
    public static func parse(_ data: Data, fetchedAt: Date) throws -> SubscriptionUsage {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ProviderError.decoding("JSON raiz inválido")
        }
        var windows: [UsageWindow] = []
        for (key, value) in root {
            guard let obj = value as? [String: Any], let utilization = number(obj["utilization"]) else { continue }
            let kind: UsageWindowKind
            switch key {
            case "five_hour": kind = .session
            case "seven_day": kind = .weekly
            case let k where k.hasPrefix("seven_day_"): kind = .weeklyModel(String(k.dropFirst("seven_day_".count)))
            default: kind = .other(key)
            }
            windows.append(UsageWindow(kind: kind, utilization: utilization / 100, resetsAt: ISO8601.parse(obj["resets_at"] as? String)))
        }
        guard !windows.isEmpty else { throw ProviderError.decoding("nenhuma janela de uso") }
        windows.sort { order($0.kind) < order($1.kind) }
        return SubscriptionUsage(fetchedAt: fetchedAt, windows: windows)
    }

    private static func number(_ any: Any?) -> Double? {
        switch any {
        case let d as Double: d
        case let i as Int: Double(i)
        case let n as NSNumber: n.doubleValue
        default: nil
        }
    }

    private static func order(_ k: UsageWindowKind) -> Int {
        switch k { case .session: 0; case .weekly: 1; case .weeklyModel: 2; case .other: 3 }
    }
}
