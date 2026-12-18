import Foundation

/// A rate-limit window of a subscription account.
public enum UsageWindowKind: Hashable, Codable, Sendable {
    case session            // rolling 5-hour session
    case weekly             // 7-day, all models
    case weeklyModel(String) // 7-day, model specific (e.g. "opus")
    case other(String)

    public var displayName: String {
        switch self {
        case .session: L("Session (5h)")
        case .weekly: L("Weekly")
        case .weeklyModel(let m): L("Weekly %@", m.capitalized)
        case .other(let k): k.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    public var shortName: String {
        switch self {
        case .session: "5h"
        case .weekly: "7d"
        case .weeklyModel(let m): "7d \(m.prefix(1).uppercased())\(m.dropFirst())"
        case .other(let k): k
        }
    }

    public var storageKey: String {
        switch self {
        case .session: "session"
        case .weekly: "weekly"
        case .weeklyModel(let m): "weekly_\(m)"
        case .other(let k): "other_\(k)"
        }
    }

    public init(storageKey: String) {
        switch storageKey {
        case "session": self = .session
        case "weekly": self = .weekly
        default:
            if storageKey.hasPrefix("weekly_") { self = .weeklyModel(String(storageKey.dropFirst(7))) }
            else if storageKey.hasPrefix("other_") { self = .other(String(storageKey.dropFirst(6))) }
            else { self = .other(storageKey) }
        }
    }

    public var isWeekly: Bool {
        switch self {
        case .weekly, .weeklyModel: true
        default: false
        }
    }
}

public struct UsageWindow: Codable, Hashable, Sendable {
    public var kind: UsageWindowKind
    /// Fraction used, 0...1 (may exceed 1 when over the limit).
    public var utilization: Double
    /// Reset time reported by the provider. Never invented: nil when unknown.
    public var resetsAt: Date?

    public init(kind: UsageWindowKind, utilization: Double, resetsAt: Date?) {
        self.kind = kind; self.utilization = utilization; self.resetsAt = resetsAt
    }

    public var remaining: Double { max(0, 1 - utilization) }
    public var isExhausted: Bool { utilization >= 0.999 }
}

/// Subscription usage snapshot (5h session + weekly limits).
public struct SubscriptionUsage: Codable, Hashable, Sendable {
    public var fetchedAt: Date
    public var windows: [UsageWindow]

    public init(fetchedAt: Date, windows: [UsageWindow]) {
        self.fetchedAt = fetchedAt; self.windows = windows
    }

    public func window(_ kind: UsageWindowKind) -> UsageWindow? { windows.first { $0.kind == kind } }
    public var session: UsageWindow? { window(.session) }
    public var weekly: UsageWindow? { window(.weekly) }
}

/// One day of API usage (Admin API). Kept separate from subscription limits on purpose.
public struct APIUsageDay: Codable, Hashable, Sendable {
    public var day: Date
    public var inputTokens: Int
    public var outputTokens: Int
    public var cacheReadTokens: Int
    public var cacheWriteTokens: Int
    public var costUSD: Double?

    public init(day: Date, inputTokens: Int = 0, outputTokens: Int = 0, cacheReadTokens: Int = 0, cacheWriteTokens: Int = 0, costUSD: Double? = nil) {
        self.day = day; self.inputTokens = inputTokens; self.outputTokens = outputTokens
        self.cacheReadTokens = cacheReadTokens; self.cacheWriteTokens = cacheWriteTokens; self.costUSD = costUSD
    }
}

public struct APIUsage: Codable, Hashable, Sendable {
    public var fetchedAt: Date
    public var days: [APIUsageDay]
    /// Where complete data ends, as reported by the API.
    public var dataRefreshedAt: Date?

    public init(fetchedAt: Date, days: [APIUsageDay], dataRefreshedAt: Date?) {
        self.fetchedAt = fetchedAt; self.days = days; self.dataRefreshedAt = dataRefreshedAt
    }

    public var totalInput: Int { days.reduce(0) { $0 + $1.inputTokens } }
    public var totalOutput: Int { days.reduce(0) { $0 + $1.outputTokens } }
    public var totalCostUSD: Double? {
        let costs = days.compactMap(\.costUSD)
        return costs.isEmpty ? nil : costs.reduce(0, +)
    }
}

/// Traffic-light level of a usage window.
public enum UsageLevel: String, Codable, Sendable, Comparable {
    case unavailable, green, yellow, red, sleeping

    private var rank: Int {
        switch self { case .unavailable: 0; case .green: 1; case .yellow: 2; case .red: 3; case .sleeping: 4 }
    }
    public static func < (a: UsageLevel, b: UsageLevel) -> Bool { a.rank < b.rank }

    public var displayName: String {
        switch self {
        case .unavailable: L("Unavailable")
        case .green: L("Healthy")
        case .yellow: L("Heads up")
        case .red: L("Critical")
        case .sleeping: L("Limit reached")
        }
    }
}

/// Configurable thresholds, expressed as fraction *remaining*.
public struct UsageThresholds: Codable, Hashable, Sendable {
    /// Green when remaining is strictly above this (default 50%).
    public var greenAbove: Double
    /// Red when remaining is strictly below this (default 20%).
    public var redBelow: Double

    public init(greenAbove: Double = 0.5, redBelow: Double = 0.2) {
        self.greenAbove = greenAbove; self.redBelow = redBelow
    }

    public static let `default` = UsageThresholds()

    public func level(for window: UsageWindow?) -> UsageLevel {
        guard let window else { return .unavailable }
        if window.isExhausted { return .sleeping }
        // Epsilon avoids float artifacts (1 - 0.8 = 0.19999…) flipping exact boundaries.
        let remaining = window.remaining
        if remaining > greenAbove + 1e-9 { return .green }
        if remaining < redBelow - 1e-9 { return .red }
        return .yellow
    }

    /// Worst level across windows (sleeping > red > yellow > green).
    public func worstLevel(_ usage: SubscriptionUsage?) -> UsageLevel {
        guard let usage, !usage.windows.isEmpty else { return .unavailable }
        return usage.windows.map { level(for: $0) }.max() ?? .unavailable
    }
}
