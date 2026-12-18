import Foundation
import Testing
@testable import ClaudeIslandKit

@Suite("Codex & Gemini local files")
struct CodexGeminiTests {
    func data(_ lines: [String]) -> Data { Data(lines.joined(separator: "\n").utf8) }

    let meta = #"{"timestamp":"2026-12-18T10:00:00.000Z","type":"session_meta","payload":{"id":"t-1","session_id":"s-1","cwd":"/Users/dev/app","originator":"codex_cli_rs","cli_version":"0.120.0"}}"#
    let user = #"{"timestamp":"2026-12-18T10:00:01.000Z","type":"event_msg","payload":{"type":"user_message","message":"Add dark mode to settings"}}"#

    @Test func currentRateLimitFormat() {
        let r = CodexLocal.parse(head: data([meta, user]), tail: data([
            #"{"timestamp":"2026-12-18T10:00:02.000Z","type":"event_msg","payload":{"type":"task_started","turn_id":"1"}}"#,
            #"{"timestamp":"2026-12-18T10:00:05.000Z","type":"event_msg","payload":{"type":"token_count","info":null,"rate_limits":{"limit_id":"codex","primary":{"used_percent":12.5,"window_minutes":300,"resets_at":1800000000},"secondary":{"used_percent":40.0,"window_minutes":10080,"resets_at":1800500000},"credits":null,"plan_type":"plus"}}}"#,
        ]))
        #expect(r.id == "t-1" && r.cwd == "/Users/dev/app")
        #expect(r.firstUserMessage == "Add dark mode to settings")
        #expect(r.working == true)
        #expect(r.planType == "plus")
        #expect(r.usage?.session?.utilization == 0.125)
        #expect(r.usage?.session?.resetsAt == Date(timeIntervalSince1970: 1_800_000_000))
        #expect(r.usage?.weekly?.utilization == 0.40)
    }

    @Test func legacyResetsInSecondsAndIdleState() {
        let r = CodexLocal.parse(head: data([meta]), tail: data([
            #"{"timestamp":"2026-12-18T10:00:00.000Z","type":"event_msg","payload":{"type":"token_count","rate_limits":{"primary":{"used_percent":80,"window_minutes":300,"resets_in_seconds":600},"secondary":null}}}"#,
            #"{"timestamp":"2026-12-18T10:00:09.000Z","type":"event_msg","payload":{"type":"task_complete","turn_id":"1"}}"#,
        ]))
        #expect(r.working == false)
        #expect(r.lastEventAt == ISO8601.parse("2026-12-18T10:00:09.000Z"))
        let base = ISO8601.parse("2026-12-18T10:00:00.000Z")!
        #expect(r.usage?.session?.resetsAt == base.addingTimeInterval(600))
        #expect(r.usage?.weekly == nil)
    }

    @Test func newestNonNullRateLimitsWinAndApiKeyHasNone() {
        let r = CodexLocal.parse(head: Data(), tail: data([
            #"{"timestamp":"t","type":"event_msg","payload":{"type":"token_count","rate_limits":{"primary":{"used_percent":10,"window_minutes":300}}}}"#,
            #"{"timestamp":"t","type":"event_msg","payload":{"type":"token_count","rate_limits":null}}"#,
        ]))
        #expect(r.usage?.session?.utilization == 0.10)
        let apiKey = CodexLocal.parse(head: Data(), tail: data([#"{"type":"event_msg","payload":{"type":"token_count","rate_limits":null}}"#]))
        #expect(apiKey.usage == nil)
    }

    @Test func veryOldFlatFields() {
        let r = CodexLocal.parse(head: Data(), tail: data([#"{"timestamp":"t","type":"event_msg","payload":{"type":"token_count","rate_limits":{"primary_used_percent":33,"weekly_used_percent":5}}}"#]))
        #expect(r.usage?.session?.utilization == 0.33)
        #expect(r.usage?.weekly?.utilization == 0.05)
    }

    @Test func enricherMatchesProcessToRolloutByCwd() async throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("ci-codex-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        let c = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        let dir = home.appendingPathComponent(String(format: "sessions/%04d/%02d/%02d", c.year!, c.month!, c.day!))
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try [meta, user, #"{"timestamp":"2026-12-18T10:00:09.000Z","type":"event_msg","payload":{"type":"task_complete"}}"#]
            .joined(separator: "\n").write(to: dir.appendingPathComponent("rollout-2026-12-18T10-00-00-t-1.jsonl"), atomically: true, encoding: .utf8)
        try #"{"id":"t-1","thread_name":"Dark mode","updated_at":"2026-12-18T10:00:00Z"}"#
            .write(to: home.appendingPathComponent("session_index.jsonl"), atomically: true, encoding: .utf8)

        let proc = ClaudeSession(pid: 4242, cwd: "/Users/dev/app", status: "busy", configDir: "process:codex", isAlive: true, tool: .codex)
        let out = await OtherAgentsEnricher(codexHome: home, geminiHome: home).enrich([proc])
        #expect(out[0].title == "Dark mode")       // user-set thread name wins over first prompt
        #expect(out[0].status == "idle")           // file state overrides the CPU guess
        #expect(CodexLocal.isInstalled(home: home))
        #expect(CodexLocal.recentRollouts(home: home).count == 1)
    }

    @Test func geminiTitles() throws {
        #expect(GeminiLocal.parseTitle(data([
            #"{"sessionId":"x","projectHash":"h","startTime":"t","kind":"main"}"#,
            #"{"id":"1","timestamp":"t","type":"user","content":[{"text":"Explain the ETL job"}]}"#,
        ])) == "Explain the ETL job")
        #expect(GeminiLocal.parseTitle(data([
            #"{"id":"1","type":"user","content":"hi"}"#, #"{"$set":{"summary":"ETL log summary"}}"#,
        ])) == "ETL log summary")

        let home = FileManager.default.temporaryDirectory.appendingPathComponent("ci-gemini-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        try FileManager.default.createDirectory(at: home.appendingPathComponent("tmp/data-pipeline/chats"), withIntermediateDirectories: true)
        try #"{"projects":{"/Users/dev/data-pipeline":"data-pipeline"}}"#.write(to: home.appendingPathComponent("projects.json"), atomically: true, encoding: .utf8)
        try #"{"id":"1","type":"user","content":[{"text":"Summarize logs"}]}"#
            .write(to: home.appendingPathComponent("tmp/data-pipeline/chats/session-2026-12-18T10-00-abcd1234.jsonl"), atomically: true, encoding: .utf8)
        #expect(GeminiLocal.title(forProject: "/Users/dev/data-pipeline", home: home) == "Summarize logs")
        #expect(GeminiLocal.title(forProject: "/other", home: home) == nil)
    }
}
