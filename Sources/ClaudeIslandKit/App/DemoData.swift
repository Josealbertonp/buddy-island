import Foundation

/// `--demo`: fictional accounts and agents for screenshots and presentations.
/// Uses an in-memory database and never touches real credentials, Claude Code files or the network.
enum Demo {
    static var isEnabled: Bool { CommandLine.arguments.contains("--demo") }
    static let start = Date()

    static let accounts: [Account] = [
        Account(name: "Pessoal", kind: .max, auth: .claudeCodeOAuth, configDir: "/demo/pessoal", isPrimary: true),
        Account(name: "Trabalho", kind: .team, auth: .claudeCodeOAuth, configDir: "/demo/trabalho"),
    ]

    struct Subscription: SubscriptionUsageProviding {
        func fetchUsage(for account: Account) async throws -> SubscriptionUsage {
            let personal = account.name == "Pessoal"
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
                              statusSince: start.addingTimeInterval(-372), title: "Refatorar autenticação OAuth",
                              lastPrompt: "migre o login para OAuth com refresh automático", configDir: "/demo/trabalho", isAlive: true),
                ClaudeSession(pid: 90002, sessionId: "demo-2", cwd: "/Users/dev/loja-web", status: "idle",
                              statusSince: start.addingTimeInterval(-160), title: "Corrigir testes do checkout",
                              lastPrompt: "os testes do carrinho estão falhando", configDir: "/demo/pessoal", isAlive: true),
                ClaudeSession(pid: 90003, sessionId: "demo-3", cwd: "/Users/dev/docs", status: "busy",
                              statusSince: start.addingTimeInterval(-65), title: "Documentar endpoints da API",
                              configDir: "/demo/trabalho", isAlive: true),
            ]
        }
    }
}
