import Foundation

/// API usage (tokens + cost) through the documented Usage and Cost Analytics API (beta):
/// `GET /v1/organizations/analytics/usage` and `/cost`, authenticated with an Admin API key
/// that Claude Island keeps in its own Keychain item. Separate from subscription limits.
public struct ClaudeAPIProvider: APIUsageProviding {
    public static let base = URL(string: "https://api.anthropic.com/v1/organizations/analytics/")!
    static let apiVersion = "2026-10-21"
    static let beta = "analytics-usage-cost-2026-08-24"

    private let http: HTTPClient
    private let keychain: KeychainStore

    public init(http: HTTPClient = URLSessionHTTPClient(), keychain: KeychainStore = .init()) {
        self.http = http
        self.keychain = keychain
    }

    public static func keychainKey(for account: Account) -> String { "admin-key.\(account.id.uuidString)" }

    public func fetchUsage(for account: Account, days: Int = 7) async throws -> APIUsage {
        guard account.auth == .adminAPIKey else { throw ProviderError.unsupported }
        guard let key = (try? keychain.get(Self.keychainKey(for: account))) ?? nil, !key.isEmpty else {
            throw ProviderError.noCredential
        }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let end = cal.startOfDay(for: Date()).addingTimeInterval(86400)
        let start = end.addingTimeInterval(-Double(max(1, min(days, 31))) * 86400)
        let headers = ["x-api-key": key, "anthropic-version": Self.apiVersion, "anthropic-beta": Self.beta]

        let usageRows = try await fetchAll("usage", start: start, end: end, headers: headers)
        // Cost is best-effort: some organizations only have the usage report.
        let costPage = try? await fetchAll("cost", start: start, end: end, headers: headers)
        return Self.merge(usage: usageRows.rows, cost: costPage?.rows,
                          refreshedAt: usageRows.refreshedAt, fetchedAt: Date())
    }

    private struct Page { var rows: [[String: Any]]; var refreshedAt: Date? }

    private func fetchAll(_ endpoint: String, start: Date, end: Date, headers: [String: String]) async throws -> Page {
        var rows: [[String: Any]] = []
        var refreshed: Date?
        var nextPage: String?
        repeat {
            var comps = URLComponents(url: Self.base.appendingPathComponent(endpoint), resolvingAgainstBaseURL: false)!
            var items = [
                URLQueryItem(name: "starting_at", value: ISO8601.string(start)),
                URLQueryItem(name: "ending_at", value: ISO8601.string(end)),
                URLQueryItem(name: "time_bucket_width", value: "1d"),
                URLQueryItem(name: "order_by", value: "time"),
                URLQueryItem(name: "limit", value: "100"),
            ]
            if let nextPage { items.append(URLQueryItem(name: "page", value: nextPage)) }
            comps.queryItems = items
            let response = try await http.get(comps.url!, headers: headers)
            switch response.status {
            case 200: break
            case 401, 403: throw ProviderError.unauthorized
            case 429: throw ProviderError.rateLimited(retryAfter: response.headers["retry-after"].flatMap(TimeInterval.init))
            default: throw ProviderError.badResponse(response.status)
            }
            guard let root = try? JSONSerialization.jsonObject(with: response.body) as? [String: Any] else {
                throw ProviderError.decoding("analytics/\(endpoint)")
            }
            rows += (root["data"] as? [[String: Any]]) ?? []
            refreshed = ISO8601.parse(root["data_refreshed_at"] as? String) ?? refreshed
            nextPage = (root["has_more"] as? Bool == true) ? root["next_page"] as? String : nil
        } while nextPage != nil && rows.count < 5000
        return Page(rows: rows, refreshedAt: refreshed)
    }

    /// Merges usage rows and cost rows into per-day totals. Cost `amount` is a decimal string in cents.
    static func merge(usage: [[String: Any]], cost: [[String: Any]]?, refreshedAt: Date?, fetchedAt: Date) -> APIUsage {
        var byDay: [Date: APIUsageDay] = [:]
        func day(_ row: [String: Any]) -> Date? { ISO8601.parse(row["starting_at"] as? String) }
        func int(_ any: Any?) -> Int { (any as? NSNumber)?.intValue ?? 0 }

        for row in usage {
            guard let d = day(row), let u = row["usage"] as? [String: Any] else { continue }
            var entry = byDay[d] ?? APIUsageDay(day: d)
            let cacheCreation = u["cache_creation"] as? [String: Any] ?? [:]
            entry.inputTokens += int(u["uncached_input_tokens"])
            entry.outputTokens += int(u["output_tokens"])
            entry.cacheReadTokens += int(u["cache_read_input_tokens"])
            entry.cacheWriteTokens += int(cacheCreation["ephemeral_1h_input_tokens"]) + int(cacheCreation["ephemeral_5m_input_tokens"])
            byDay[d] = entry
        }
        if let cost {
            for row in cost {
                guard let d = day(row), let c = row["cost"] as? [String: Any],
                      let amount = (c["amount"] as? String).flatMap(Double.init) ?? (c["amount"] as? NSNumber)?.doubleValue else { continue }
                var entry = byDay[d] ?? APIUsageDay(day: d)
                entry.costUSD = (entry.costUSD ?? 0) + amount / 100
                byDay[d] = entry
            }
        }
        return APIUsage(fetchedAt: fetchedAt, days: byDay.values.sorted { $0.day < $1.day }, dataRefreshedAt: refreshedAt)
    }
}
