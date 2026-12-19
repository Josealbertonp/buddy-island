import Foundation
import Testing
@testable import BuddyIslandKit

@Suite("Multiple AI tools")
struct MultiAITests {
    @Test func classifiesProcesses() {
        #expect(AgentProcessScanner.classify(name: "codex", args: ["codex"]) == .codex)
        #expect(AgentProcessScanner.classify(name: "node", args: ["node", "/opt/homebrew/lib/node_modules/@openai/codex/bin/codex.js"]) == .codex)
        #expect(AgentProcessScanner.classify(name: "node", args: ["node", "/opt/homebrew/bin/gemini"]) == .gemini)
        #expect(AgentProcessScanner.classify(name: "node", args: ["node", "/x/@google/gemini-cli/dist/index.js"]) == .gemini)
        #expect(AgentProcessScanner.classify(name: "node", args: ["/Users/a/.local/bin/cursor-agent", "--use-system-ca"]) == .cursor)
        // Cursor's CLI now ships as the Grok CLI; its node helpers must not count as extra agents.
        #expect(AgentProcessScanner.classify(name: "grok", args: ["grok"]) == .cursor)
        #expect(AgentProcessScanner.classify(name: "agent-host-2.0.", args: ["grok"]) == .cursor)
        #expect(AgentProcessScanner.classify(name: "agent-host-2.0.", args: ["/usr/bin/something"]) == nil)
        // The Cursor IDE's background worker isn't a terminal agent.
        #expect(AgentProcessScanner.classify(name: "node", args: ["/Users/a/Library/Application Support/Cursor/User/globalStorage/anysphere.cursor-agent-worker/agent-cli/.local/bin/cursor-agent", "worker"]) == nil)
        #expect(AgentProcessScanner.classify(name: "node", args: ["/Users/a/.grok/runtime/abc/node/bin/node", "--use-system-ca"]) == nil)
        #expect(AgentProcessScanner.classify(name: "claude.exe", args: ["claude"]) == nil)       // has its own session files
        #expect(AgentProcessScanner.classify(name: "node", args: ["node", "server.js"]) == nil)
        #expect(AgentProcessScanner.classify(name: "Safari", args: []) == nil)
    }

    @Test func buFramesAndToolVariants() {
        for (name, frames) in [("idle", BuSprites.idle), ("work", BuSprites.work), ("panic", BuSprites.panic), ("sleep", BuSprites.sleep)] {
            #expect(!frames.isEmpty, "\(name)")
            for f in frames {
                #expect(f.count == BuSprites.height && f.allSatisfy { $0.count == BuSprites.width }, "\(name) frame size")
                #expect(f.joined().allSatisfy { $0 == "." || BuSprites.palette[$0] != nil }, "\(name) unknown colour")
            }
        }
        #expect(BuSprites.idle.count == 4 && BuSprites.work.count == 4 && BuSprites.panic.count == 4 && BuSprites.sleep.count == 6)
        // Every reaction has frames; every AI has its own body colour; Claude keeps Bu's original.
        for state in MascotState.allCases { #expect(!MascotSprites.grids(for: state).isEmpty, "\(state)") }
        let bodies = AITool.allCases.map { t in MascotSprites.palette(for: t)["b"].map { "\($0.0),\($0.1),\($0.2)" } ?? "" }
        #expect(Set(bodies).count == AITool.allCases.count)
        #expect(MascotSprites.palette(for: .claude)["b"]! == BuSprites.palette["b"]!)
        #expect(AITool.claude.mascotName == "Bu")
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
        let model = AppModel(database: db, keychain: KeychainStore(service: "dev.buddyisland.tests"),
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
