import Foundation
import Testing
@testable import ClaudeIslandKit

@Suite("Claude Code status line (official limits)")
struct StatusLineTests {
    func tmp() -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("ci-sl-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    let payload = #"{"session_id":"s","transcript_path":"/Users/dev/.claude/projects/-Users-dev-app/s.jsonl","model":{"display_name":"Opus"},"rate_limits":{"five_hour":{"used_percentage":19,"resets_at":1797651600},"seven_day":{"used_percentage":36,"resets_at":1798149600}}}"#

    @Test func recordsLimitsPerConfigDirAndPrintsSummary() throws {
        let d = tmp(); defer { try? FileManager.default.removeItem(at: d) }
        let snap = d.appendingPathComponent("snap.json"), chain = d.appendingPathComponent("chain.txt")
        let out = ClaudeStatusLine.handle(stdin: Data(payload.utf8), now: Date(timeIntervalSince1970: 1_797_640_000), snapshot: snap, chain: chain)
        #expect(out == "5h 19% · 7d 36%")
        let u = try #require(ClaudeStatusLine.usage(configDir: "/Users/dev/.claude", file: snap))
        #expect(u.session?.utilization == 0.19 && u.weekly?.utilization == 0.36)
        #expect(u.session?.resetsAt == Date(timeIntervalSince1970: 1_797_651_600))
        #expect(u.fetchedAt == Date(timeIntervalSince1970: 1_797_640_000))
        #expect(ClaudeStatusLine.usage(configDir: "/Users/dev/.claude-work", file: snap) == nil)   // other account untouched
    }

    @Test func noRateLimitsKeepsLastValuesAndChainsUserStatusLine() throws {
        let d = tmp(); defer { try? FileManager.default.removeItem(at: d) }
        let snap = d.appendingPathComponent("snap.json"), chain = d.appendingPathComponent("chain.txt")
        _ = ClaudeStatusLine.handle(stdin: Data(payload.utf8), snapshot: snap, chain: chain)
        try "echo my-status".write(to: chain, atomically: true, encoding: .utf8)
        let out = ClaudeStatusLine.handle(stdin: Data(#"{"transcript_path":"/Users/dev/.claude/projects/a/b.jsonl"}"#.utf8), snapshot: snap, chain: chain)
        #expect(out == "my-status")                                  // user's line kept; ours absent without data
        #expect(ClaudeStatusLine.usage(configDir: "/Users/dev/.claude", file: snap)?.session?.utilization == 0.19)
        #expect(ClaudeStatusLine.handle(stdin: Data(payload.utf8), snapshot: snap, chain: chain) == "my-status  ·  5h 19% · 7d 36%")
    }

    @Test func installBacksUpChainsAndUninstallRestores() throws {
        let d = tmp(); defer { try? FileManager.default.removeItem(at: d) }
        let settings = d.appendingPathComponent("settings.json"), chain = d.appendingPathComponent("chain.txt")
        try #"{"theme":"dark","statusLine":{"type":"command","command":"~/my-line.sh"}}"#.write(to: settings, atomically: true, encoding: .utf8)

        try ClaudeStatusLine.install(command: "'/A/ClaudeIsland' --statusline", settings: settings, chain: chain)
        #expect(ClaudeStatusLine.isInstalled(settings: settings))
        #expect(try String(contentsOf: chain, encoding: .utf8) == "~/my-line.sh")
        let root = try JSONSerialization.jsonObject(with: Data(contentsOf: settings)) as! [String: Any]
        #expect(root["theme"] as? String == "dark")                  // other settings preserved
        #expect((root["statusLine"] as? [String: Any])?["refreshInterval"] as? Int == 60)
        let backups = try FileManager.default.contentsOfDirectory(atPath: d.path).filter { $0.contains("claudeisland-backup") }
        #expect(backups.count == 1)

        try ClaudeStatusLine.uninstall(settings: settings, chain: chain)
        #expect(!ClaudeStatusLine.isInstalled(settings: settings))
        #expect(ClaudeStatusLine.currentCommand(settings: settings) == "~/my-line.sh")
    }

    @Test func installWithoutExistingStatusLineAndUninstallRemovesKey() throws {
        let d = tmp(); defer { try? FileManager.default.removeItem(at: d) }
        let settings = d.appendingPathComponent("settings.json"), chain = d.appendingPathComponent("chain.txt")
        try #"{"theme":"dark"}"#.write(to: settings, atomically: true, encoding: .utf8)
        try ClaudeStatusLine.install(command: "x --statusline", settings: settings, chain: chain)
        #expect(!FileManager.default.fileExists(atPath: chain.path))
        try ClaudeStatusLine.uninstall(settings: settings, chain: chain)
        let root = try JSONSerialization.jsonObject(with: Data(contentsOf: settings)) as! [String: Any]
        #expect(root["statusLine"] == nil && root["theme"] as? String == "dark")
    }

    @Test func configDirFromTranscript() {
        #expect(ClaudeStatusLine.configDir(fromTranscript: "/Users/a/.claude-work/projects/x/y.jsonl") == "/Users/a/.claude-work")
    }
}
