import Foundation

private let encoder: JSONEncoder = {
    let e = JSONEncoder()
    e.dateEncodingStrategy = .secondsSince1970
    e.outputFormatting = [.sortedKeys]
    return e
}()

private let decoder: JSONDecoder = {
    let d = JSONDecoder()
    d.dateDecodingStrategy = .secondsSince1970
    return d
}()

/// Persistence for accounts (never secrets — those live in the Keychain).
public struct AccountRepository: Sendable {
    let db: Database
    public init(db: Database) { self.db = db }

    public func all() async throws -> [Account] {
        try await db.query("SELECT json FROM accounts ORDER BY sort_order, rowid").compactMap { row in
            guard let json = row["json"]?.string else { return nil }
            return try? decoder.decode(Account.self, from: Data(json.utf8))
        }
    }

    public func save(_ account: Account, order: Int? = nil) async throws {
        let json = String(decoding: try encoder.encode(account), as: UTF8.self)
        let existing = try await db.query("SELECT sort_order FROM accounts WHERE id=?", [.text(account.id.uuidString)]).first
        let sort: Int64
        if let order { sort = Int64(order) }
        else if let current = existing?["sort_order"]?.int { sort = current }
        else { sort = (try await db.query("SELECT COALESCE(MAX(sort_order),0)+1 AS n FROM accounts").first?["n"]?.int) ?? 0 }
        try await db.execute(
            "INSERT OR REPLACE INTO accounts(id, json, sort_order) VALUES(?,?,?)",
            [.text(account.id.uuidString), .text(json), .int(sort)]
        )
    }

    public func delete(_ id: UUID) async throws {
        try await db.execute("DELETE FROM accounts WHERE id=?", [.text(id.uuidString)])
        try await db.execute("DELETE FROM usage_samples WHERE account_id=?", [.text(id.uuidString)])
        try await db.execute("DELETE FROM resets WHERE account_id=?", [.text(id.uuidString)])
        try await db.execute("DELETE FROM api_usage WHERE account_id=?", [.text(id.uuidString)])
    }
}

public struct UsageSample: Hashable, Sendable, Identifiable {
    public var id: String { "\(accountId)-\(window.storageKey)-\(fetchedAt.timeIntervalSince1970)" }
    public var accountId: UUID
    public var window: UsageWindowKind
    public var utilization: Double
    public var resetsAt: Date?
    public var fetchedAt: Date
}

public struct ResetRecord: Hashable, Sendable, Identifiable {
    public var id: String { "\(accountId)-\(window.storageKey)-\(resetAt.timeIntervalSince1970)" }
    public var accountId: UUID
    public var window: UsageWindowKind
    public var resetAt: Date
    public var peakUtilization: Double
}

public struct UsageHistoryRepository: Sendable {
    let db: Database
    public init(db: Database) { self.db = db }

    public func record(_ usage: SubscriptionUsage, for accountId: UUID) async throws {
        for w in usage.windows {
            try await db.execute(
                "INSERT INTO usage_samples(account_id, window, utilization, resets_at, fetched_at) VALUES(?,?,?,?,?)",
                [.text(accountId.uuidString), .text(w.kind.storageKey), .double(w.utilization),
                 w.resetsAt.map { .double($0.timeIntervalSince1970) } ?? .null, .double(usage.fetchedAt.timeIntervalSince1970)]
            )
        }
    }

    public func samples(accountId: UUID, since: Date) async throws -> [UsageSample] {
        try await db.query(
            "SELECT window, utilization, resets_at, fetched_at FROM usage_samples WHERE account_id=? AND fetched_at>=? ORDER BY fetched_at",
            [.text(accountId.uuidString), .double(since.timeIntervalSince1970)]
        ).compactMap { r in
            guard let w = r["window"]?.string, let u = r["utilization"]?.double, let f = r["fetched_at"]?.double else { return nil }
            return UsageSample(accountId: accountId, window: UsageWindowKind(storageKey: w), utilization: u,
                               resetsAt: r["resets_at"]?.double.map { Date(timeIntervalSince1970: $0) },
                               fetchedAt: Date(timeIntervalSince1970: f))
        }
    }

    public func latest(accountId: UUID) async throws -> SubscriptionUsage? {
        let rows = try await db.query(
            """
            SELECT s.window, s.utilization, s.resets_at, s.fetched_at FROM usage_samples s
            WHERE s.account_id=? AND s.fetched_at=(SELECT MAX(fetched_at) FROM usage_samples WHERE account_id=?)
            """,
            [.text(accountId.uuidString), .text(accountId.uuidString)]
        )
        guard let first = rows.first, let fetched = first["fetched_at"]?.double else { return nil }
        let windows = rows.compactMap { r -> UsageWindow? in
            guard let w = r["window"]?.string, let u = r["utilization"]?.double else { return nil }
            return UsageWindow(kind: UsageWindowKind(storageKey: w), utilization: u,
                               resetsAt: r["resets_at"]?.double.map { Date(timeIntervalSince1970: $0) })
        }
        return SubscriptionUsage(fetchedAt: Date(timeIntervalSince1970: fetched), windows: windows)
    }

    public func recordReset(accountId: UUID, window: UsageWindowKind, resetAt: Date, peak: Double) async throws {
        try await db.execute(
            "INSERT OR IGNORE INTO resets(account_id, window, reset_at, peak_utilization, recorded_at) VALUES(?,?,?,?,?)",
            [.text(accountId.uuidString), .text(window.storageKey), .double(resetAt.timeIntervalSince1970),
             .double(peak), .double(Date().timeIntervalSince1970)]
        )
    }

    public func resets(accountId: UUID?, limit: Int = 100) async throws -> [ResetRecord] {
        let rows: [SQLRow]
        if let accountId {
            rows = try await db.query("SELECT * FROM resets WHERE account_id=? ORDER BY reset_at DESC LIMIT ?",
                                      [.text(accountId.uuidString), .int(Int64(limit))])
        } else {
            rows = try await db.query("SELECT * FROM resets ORDER BY reset_at DESC LIMIT ?", [.int(Int64(limit))])
        }
        return rows.compactMap { r in
            guard let a = r["account_id"]?.string.flatMap(UUID.init), let w = r["window"]?.string,
                  let at = r["reset_at"]?.double, let p = r["peak_utilization"]?.double else { return nil }
            return ResetRecord(accountId: a, window: UsageWindowKind(storageKey: w), resetAt: Date(timeIntervalSince1970: at), peakUtilization: p)
        }
    }

    /// Keeps the database small: drops samples older than `days`.
    public func prune(olderThan days: Int) async throws {
        let cutoff = Date().addingTimeInterval(-Double(days) * 86400).timeIntervalSince1970
        try await db.execute("DELETE FROM usage_samples WHERE fetched_at<?", [.double(cutoff)])
        try await db.execute("DELETE FROM events WHERE created_at<?", [.double(cutoff)])
    }

    public func saveAPIUsage(_ usage: APIUsage, for accountId: UUID) async throws {
        for d in usage.days {
            try await db.execute(
                """
                INSERT OR REPLACE INTO api_usage(account_id, day, input_tokens, output_tokens, cache_read_tokens, cache_write_tokens, cost_usd)
                VALUES(?,?,?,?,?,?,?)
                """,
                [.text(accountId.uuidString), .double(d.day.timeIntervalSince1970), .int(Int64(d.inputTokens)),
                 .int(Int64(d.outputTokens)), .int(Int64(d.cacheReadTokens)), .int(Int64(d.cacheWriteTokens)),
                 d.costUSD.map { .double($0) } ?? .null]
            )
        }
    }

    public func apiUsage(accountId: UUID, since: Date) async throws -> [APIUsageDay] {
        try await db.query("SELECT * FROM api_usage WHERE account_id=? AND day>=? ORDER BY day",
                           [.text(accountId.uuidString), .double(since.timeIntervalSince1970)]).compactMap { r in
            guard let day = r["day"]?.double else { return nil }
            return APIUsageDay(day: Date(timeIntervalSince1970: day),
                               inputTokens: Int(r["input_tokens"]?.int ?? 0), outputTokens: Int(r["output_tokens"]?.int ?? 0),
                               cacheReadTokens: Int(r["cache_read_tokens"]?.int ?? 0), cacheWriteTokens: Int(r["cache_write_tokens"]?.int ?? 0),
                               costUSD: r["cost_usd"]?.double)
        }
    }
}

public struct EventRepository: Sendable {
    let db: Database
    public init(db: Database) { self.db = db }

    public func save(_ alert: IslandAlert) async throws {
        try await db.execute(
            "INSERT OR REPLACE INTO events(id, account_id, kind, dedup_key, title, message, created_at) VALUES(?,?,?,?,?,?,?)",
            [.text(alert.id.uuidString), .text(alert.accountId.uuidString), .text(alert.kind.rawValue), .text(alert.dedupKey),
             .text(alert.title), .text(alert.message), .double(alert.createdAt.timeIntervalSince1970)]
        )
    }

    public func recent(limit: Int = 50) async throws -> [IslandAlert] {
        try await db.query("SELECT * FROM events ORDER BY created_at DESC LIMIT ?", [.int(Int64(limit))]).compactMap { r in
            guard let id = r["id"]?.string.flatMap(UUID.init), let a = r["account_id"]?.string.flatMap(UUID.init),
                  let k = r["kind"]?.string.flatMap(AlertKind.init(rawValue:)), let t = r["created_at"]?.double else { return nil }
            return IslandAlert(id: id, accountId: a, accountName: "", kind: k, windowKey: nil, title: r["title"]?.string ?? "",
                               message: r["message"]?.string ?? "", createdAt: Date(timeIntervalSince1970: t),
                               dedupKey: r["dedup_key"]?.string ?? "")
        }
    }

    /// Dedup keys already fired since `since` (survives app restarts).
    public func firedKeys(since: Date) async throws -> Set<String> {
        Set(try await db.query("SELECT dedup_key FROM events WHERE created_at>=?", [.double(since.timeIntervalSince1970)])
            .compactMap { $0["dedup_key"]?.string })
    }
}

public struct SettingsRepository: Sendable {
    let db: Database
    public init(db: Database) { self.db = db }

    public func load() async -> AppSettings {
        guard let json = try? await db.query("SELECT json FROM settings WHERE key='app'").first?["json"]?.string,
              let s = try? decoder.decode(AppSettings.self, from: Data(json.utf8)) else { return AppSettings() }
        return s
    }

    public func save(_ settings: AppSettings) async throws {
        let json = String(decoding: try encoder.encode(settings), as: UTF8.self)
        try await db.execute("INSERT OR REPLACE INTO settings(key, json) VALUES('app', ?)", [.text(json)])
    }
}
