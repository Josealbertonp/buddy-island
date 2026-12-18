import Foundation
import Testing
@testable import ClaudeIslandKit

@Suite("Session actions")
@MainActor
struct SessionActionTests {
    /// Spawns `sleep` under a chosen executable name (a copy of /bin/sleep), so we never touch real sessions.
    func spawn(named name: String) throws -> Process {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ci-proc-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let exe = dir.appendingPathComponent(name)
        try FileManager.default.copyItem(atPath: "/bin/sleep", toPath: exe.path)
        let p = Process()
        p.executableURL = exe
        p.arguments = ["30"]
        try p.run()
        return p
    }

    func session(_ p: Process) -> ClaudeSession {
        ClaudeSession(pid: p.processIdentifier, sessionId: "t", status: "busy", configDir: "/tmp", isAlive: true)
    }

    @Test func inspectorBasics() {
        #expect(ProcessInspector.parentPID(of: getpid()) == getppid())
        #expect(ProcessInspector.name(of: getpid()) != nil)
        #expect(ProcessInspector.isAlive(getpid()))
    }

    @Test func endsAClaudeNamedProcessGracefully() async throws {
        let p = try spawn(named: "claude")
        defer { if p.isRunning { p.terminate() } }
        #expect(ProcessInspector.name(of: p.processIdentifier) == "claude")
        let r = await SessionActions.end(session(p), force: false)
        #expect(r == .ended)
        #expect(!ProcessInspector.isAlive(p.processIdentifier) || !p.isRunning)
    }

    @Test func refusesWhenPidBelongsToAnotherProgram() async throws {
        let p = try spawn(named: "sleep")
        defer { p.terminate() }
        let r = await SessionActions.end(session(p), force: false)
        if case .refused = r {} else { Issue.record("expected refusal, got \(r)") }
        #expect(p.isRunning)   // untouched
    }

    @Test func notRunning() async {
        let s = ClaudeSession(pid: 999_999, configDir: "/tmp", isAlive: true)
        #expect(await SessionActions.end(s, force: false) == .notRunning)
    }

    @Test func tabScriptsTargetTTY() {
        #expect(SessionActions.tabScript(bundleID: "com.apple.Terminal", tty: "/dev/ttys003")?.contains("\"/dev/ttys003\"") == true)
        #expect(SessionActions.tabScript(bundleID: "com.googlecode.iterm2", tty: "/dev/ttys004")?.contains("sessions of t") == true)
        #expect(SessionActions.tabScript(bundleID: "dev.warp.Warp-Stable", tty: "/dev/ttys001") == nil)
    }
}

@Suite("Tab focusing")
struct TabFocusTests {
    @Test func titleNormalizationIgnoresGlyphsSpacesAndAccents() {
        #expect(AXTabFocuser.normalize("✳ teste1") == "teste1")
        #expect(AXTabFocuser.normalize("◐ Claude Island para macOS") == "claudeislandparamacos")
        #expect(AXTabFocuser.normalize("Refatorar autenticação") == "refatorarautenticacao")
        let needles = ["teste 1", "Claude Island para macOS"].map(AXTabFocuser.normalize)
        #expect(AXTabFocuser.titleMatches("✳ teste1", needles: needles))
        #expect(AXTabFocuser.titleMatches("◑ Claude Island para macOS", needles: needles))
        #expect(!AXTabFocuser.titleMatches("~/Documents/ClaudeIsland", needles: needles))
        #expect(!AXTabFocuser.titleMatches("", needles: needles))
    }

    @Test func waitingStatusCountsAsWaitingForUser() {
        let s = ClaudeSession(pid: 1, status: "waiting", configDir: "/c", isAlive: true)
        #expect(s.isWaiting && !s.isWorking)
        #expect(ClaudeSession(pid: 1, status: "idle", configDir: "/c", isAlive: true).isWaiting)
    }
}
