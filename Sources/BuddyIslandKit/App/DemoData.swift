import Foundation

/// `--demo`: fictional accounts and agents for screenshots and presentations.
/// Uses an in-memory database and never touches real credentials, Claude Code files or the network.
enum Demo {
    static var isEnabled: Bool { CommandLine.arguments.contains("--demo") }
    static let start = Date()

    /// Fictional data follows the interface language so screenshots read naturally in both.
    private static func t(_ en: String, _ pt: String) -> String { L10n.isPortuguese ? pt : en }

    static var accounts: [Account] {
        [
            Account(name: t("Personal", "Pessoal"), kind: .max, auth: .claudeCodeOAuth, configDir: "/demo/personal", isPrimary: true),
            Account(name: t("Work", "Trabalho"), kind: .team, auth: .claudeCodeOAuth, configDir: "/demo/work"),
        ]
    }

    struct Subscription: SubscriptionUsageProviding {
        func fetchUsage(for account: Account) async throws -> SubscriptionUsage {
            let personal = account.configDir == "/demo/personal"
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
                              statusSince: start.addingTimeInterval(-372), title: t("Refactor OAuth authentication", "Refatorar autenticação OAuth"),
                              lastPrompt: t("migrate the login to OAuth with automatic refresh", "migre o login para OAuth com refresh automático"), configDir: "/demo/work", isAlive: true),
                ClaudeSession(pid: 90002, sessionId: "demo-2", cwd: t("/Users/dev/web-store", "/Users/dev/loja-web"), status: "idle",
                              statusSince: start.addingTimeInterval(-160), title: t("Fix checkout tests", "Corrigir testes do checkout"),
                              lastPrompt: t("the cart tests are failing", "os testes do carrinho estão falhando"), configDir: "/demo/personal", isAlive: true),
                ClaudeSession(pid: 90003, sessionId: "demo-3", cwd: "/Users/dev/docs", status: "busy",
                              statusSince: start.addingTimeInterval(-65), title: t("Document API endpoints", "Documentar endpoints da API"),
                              configDir: "/demo/work", isAlive: true),
                ClaudeSession(pid: 90004, sessionId: "demo-4", cwd: "/Users/dev/mobile-app", status: "busy",
                              statusSince: start.addingTimeInterval(-41), title: t("Migrate push notifications", "Migrar notificações push"),
                              configDir: "process:codex", isAlive: true, tool: .codex),
                ClaudeSession(pid: 90005, sessionId: "demo-5", cwd: "/Users/dev/data-pipeline", status: "idle",
                              statusSince: start.addingTimeInterval(-540), title: t("Summarize the ETL logs", "Resumir os logs do ETL"),
                              configDir: "process:gemini", isAlive: true, tool: .gemini),
            ]
        }
    }
}
