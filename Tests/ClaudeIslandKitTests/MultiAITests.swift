import Foundation
import Testing
@testable import ClaudeIslandKit

@Suite("Multiple AI tools")
struct MultiAITests {
    @Test func classifiesProcesses() {
        #expect(AgentProcessScanner.classify(name: "codex", args: ["codex"]) == .codex)
        #expect(AgentProcessScanner.classify(name: "node", args: ["node", "/opt/homebrew/lib/node_modules/@openai/codex/bin/codex.js"]) == .codex)
        #expect(AgentProcessScanner.classify(name: "node", args: ["node", "/opt/homebrew/bin/gemini"]) == .gemini)
        #expect(AgentProcessScanner.classify(name: "node", args: ["node", "/x/@google/gemini-cli/dist/index.js"]) == .gemini)
        #expect(AgentProcessScanner.classify(name: "node", args: ["/Users/a/.local/bin/cursor-agent", "--use-system-ca"]) == .cursor)
        #expect(AgentProcessScanner.classify(name: "claude.exe", args: ["claude"]) == nil)       // has its own session files
        #expect(AgentProcessScanner.classify(name: "node", args: ["node", "server.js"]) == nil)
        #expect(AgentProcessScanner.classify(name: "Safari", args: []) == nil)
    }

    @Test func mascotsGetAccessoriesWithoutTouchingClawd() {
        let idle = ClawdSprites.idle
        #expect(ClawdSprites.accessorize(idle, for: .claude) == idle)
        for tool in [AITool.codex, .gemini, .cursor] {
            let g = ClawdSprites.accessorize(idle, for: tool)
            #expect(g != idle, "\(tool) has no accessory")
            #expect(g.count == idle.count && zip(g, idle).allSatisfy { $0.count == $1.count })   // same size
            #expect(ClawdSprites.palette(for: tool)["a"] != nil)
        }
        // Arms-up poses have no free row above the body: unchanged, never corrupted.
        #expect(ClawdSprites.accessorize(ClawdSprites.jump, for: .gemini) == ClawdSprites.jump)
    }

    struct Sessions: AccountDiscoveryProviding {
        let list: [ClaudeSession]
        func discoverConfigs(extraDirs: [String]) async -> [DiscoveredConfig] { [] }
        func discoverTokenFiles() async -> [DiscoveredTokenFile] { [] }
        func scanSessions(configDirs: [String]) async -> [ClaudeSession] { list }
    }

    @MainActor
    @Test func activeToolFollowsMostRecentAgentAndHonoursFixedChoice() async throws {
        let now = Date()
        func s(_ tool: AITool, _ status: String, _ ago: TimeInterval) -> ClaudeSession {
            ClaudeSession(pid: Int32.random(in: 1000...9999), sessionId: UUID().uuidString, status: status,
                          statusSince: now - ago, configDir: "/c", isAlive: true, tool: tool)
        }
        let db = try Database.inMemory(); try await db.migrate()
        let model = AppModel(database: db, keychain: KeychainStore(service: "dev.claudeisland.tests"),
                             discovery: Sessions(list: [s(.claude, "busy", 300), s(.codex, "busy", 20), s(.gemini, "idle", 5)]),
                             agentScanner: nil)
        #expect(model.activeTool == .claude)               // no sessions yet → primary/default
        await model.refreshSessions()
        #expect(model.activeTool == .codex)                // most recently started working
        model.settings.mascot.character = .gemini
        #expect(model.activeTool == .gemini)               // fixed choice wins
    }

    @Test func oldAccountsDecodeAsClaude() throws {
        let json = #"{"id":"6F1B2A9E-0000-0000-0000-000000000001","name":"x","kind":"pro","auth":"claudeCodeOAuth","isMonitored":true,"isPrimary":true,"createdAt":0}"#
        let a = try JSONDecoder().decode(Account.self, from: Data(json.utf8))
        #expect(a.aiTool == .claude && a.tool == nil)
    }
}
