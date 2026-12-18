import Foundation

/// `--demo`: fictional accounts and agents for screenshots and presentations.
/// Uses an in-memory database and never touches real credentials, Claude Code files or the network.
enum Demo {
    static var isEnabled: Bool { CommandLine.arguments.contains("--demo") }
    static let start = Date()

    static let accounts: [Account] = [
        Account(name: "Personal", kind: .max, auth: .claudeCodeOAuth, configDir: "/demo/personal", isPrimary: true),
        Account(name: "Work", kind: .team, auth: .claudeCodeOAuth, configDir: "/demo/work"),
    ]

    struct Subscription: SubscriptionUsageProviding {
        func fetchUsage(for account: Account) async throws -> SubscriptionUsage {
            let personal = account.name == "Personal"
            let s: Double = personal ? 0.42 : 0.71
            let w: Double = personal ? 0.18 : 0.39
            let sReset: TimeInterval = personal ? 8_000 : 3_480        // 2h13m / 58m
            let wReset: TimeInterval = personal ? 367_200 : 183_600    // 4d6h / 2d3h
            return SubscriptionUsage(fetchedAt: Date(), windows: [
                UsageWindow(kind: .session, utilization: s, resetsAt: start.addingTimeInterval(sReset)),
                UsageWindow(kind: .weekly, utilization: w, resetsAt: start.addingTimeInterval(wReset)),
            ])
        }
    }

    struct Discovery: AccountDiscoveryProviding {
        func discoverConfigs(extraDirs: [String]) async -> [DiscoveredConfig] { [] }
        func discoverTokenFiles() async -> [DiscoveredTokenFile] { [] }
        func scanSessions(configDirs: [String]) async -> [ClaudeSession] {
            [
                ClaudeSession(pid: 90001, sessionId: "demo-1", cwd: "/Users/dev/api-gateway", status: "busy",
                              statusSince: start.addingTimeInterval(-372), title: "Refactor OAuth authentication",
                              lastPrompt: "migrate the login to OAuth with automatic refresh", configDir: "/demo/work", isAlive: true),
                ClaudeSession(pid: 90002, sessionId: "demo-2", cwd: "/Users/dev/web-store", status: "idle",
                              statusSince: start.addingTimeInterval(-160), title: "Fix checkout tests",
                              lastPrompt: "the cart tests are failing", configDir: "/demo/personal", isAlive: true),
                ClaudeSession(pid: 90003, sessionId: "demo-3", cwd: "/Users/dev/docs", status: "busy",
                              statusSince: start.addingTimeInterval(-65), title: "Document API endpoints",
                              configDir: "/demo/work", isAlive: true),
            ]
        }
    }
}
