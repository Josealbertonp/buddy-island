import Foundation
import Testing
@testable import ClaudeIslandKit

@Suite("Agents")
struct AgentTests {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func session(_ status: String, since: Date, id: String = "s1", title: String? = "Refatorar login", alive: Bool = true) -> ClaudeSession {
        ClaudeSession(pid: 1, sessionId: id, cwd: "/Users/a/app", status: status, statusSince: since, title: title,
                      configDir: "/Users/a/.claude", isAlive: alive)
    }

    @Test func busyToIdleEmitsOneEventWithWorkDuration() {
        var t = AgentActivityTracker(reminderMinutes: [5, 15])
        #expect(t.update(sessions: [session("busy", since: t0)], now: t0).isEmpty)          // first sighting
        #expect(t.update(sessions: [session("busy", since: t0)], now: t0.addingTimeInterval(60)).isEmpty)
        let done = t0.addingTimeInterval(12 * 60)
        let ev = t.update(sessions: [session("idle", since: done)], now: done)
        #expect(ev == [.becameIdle(sessionKey: "s1", title: "Refatorar login", project: "app", workedFor: TimeInterval(12 * 60), accountId: nil)])
        #expect(t.update(sessions: [session("idle", since: done)], now: done.addingTimeInterval(30)).isEmpty) // no repeat
    }

    @Test func remindersFireOnceEach() {
        var t = AgentActivityTracker(reminderMinutes: [5, 15])
        _ = t.update(sessions: [session("busy", since: t0)], now: t0)
        let idle = t0.addingTimeInterval(60)
        _ = t.update(sessions: [session("idle", since: idle)], now: idle)
        #expect(t.update(sessions: [session("idle", since: idle)], now: idle.addingTimeInterval(4 * 60)).isEmpty)
        let r5 = t.update(sessions: [session("idle", since: idle)], now: idle.addingTimeInterval(5 * 60 + 1))
        #expect(r5 == [.stillWaiting(sessionKey: "s1", title: "Refatorar login", project: "app", minutes: 5, accountId: nil)])
        #expect(t.update(sessions: [session("idle", since: idle)], now: idle.addingTimeInterval(6 * 60)).isEmpty)
        let r15 = t.update(sessions: [session("idle", since: idle)], now: idle.addingTimeInterval(15 * 60 + 1))
        #expect(r15.count == 1)
    }

    @Test func agentsIdleAtLaunchDoNotAlert() {
        var t = AgentActivityTracker(reminderMinutes: [5])
        _ = t.update(sessions: [session("idle", since: t0)], now: t0)
        #expect(t.update(sessions: [session("idle", since: t0)], now: t0.addingTimeInterval(3600)).isEmpty)
    }

    @Test func workingAgainResetsCycle() {
        var t = AgentActivityTracker(reminderMinutes: [])
        _ = t.update(sessions: [session("busy", since: t0)], now: t0)
        _ = t.update(sessions: [session("idle", since: t0.addingTimeInterval(60))], now: t0.addingTimeInterval(60))
        _ = t.update(sessions: [session("busy", since: t0.addingTimeInterval(120))], now: t0.addingTimeInterval(120))
        let ev = t.update(sessions: [session("idle", since: t0.addingTimeInterval(420))], now: t0.addingTimeInterval(420))
        #expect(ev.count == 1)
        if case let .becameIdle(_, _, _, worked, _) = ev.first { #expect(worked == 300) }
    }

    @Test func shellCountsAsWorkingAndDeadSessionsIgnored() {
        #expect(session("shell", since: t0).isWorking)
        #expect(!session("busy", since: t0, alive: false).isWorking)
        var t = AgentActivityTracker()
        _ = t.update(sessions: [session("busy", since: t0)], now: t0)
        #expect(t.update(sessions: [session("idle", since: t0, alive: false)], now: t0.addingTimeInterval(10)).isEmpty)
    }

    @Test func displayTitleFallbacks() {
        #expect(session("idle", since: t0, title: "Corrigir bug").displayTitle == "Corrigir bug")
        #expect(session("idle", since: t0, title: nil).displayTitle == "app")
    }

    @Test func transcriptTailParsing() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ci-tr-\(UUID().uuidString)")
        let proj = dir.appendingPathComponent("projects").appendingPathComponent(SessionTranscriptReader.encode(cwd: "/Users/a/my.app"))
        try FileManager.default.createDirectory(at: proj, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        var lines = [#"{"type":"ai-title","aiTitle":"Título antigo","sessionId":"abc"}"#]
        for i in 0..<2000 { lines.append(#"{"type":"user","message":{"content":"linha \#(i) com bastante texto para ocupar espaço"}}"#) }
        lines.append(#"{"type":"last-prompt","lastPrompt":"adicione testes","sessionId":"abc"}"#)
        lines.append(#"{"type":"ai-title","aiTitle":"Adicionar testes ao login","sessionId":"abc"}"#)
        try lines.joined(separator: "\n").write(to: proj.appendingPathComponent("abc.jsonl"), atomically: true, encoding: .utf8)

        #expect(SessionTranscriptReader.encode(cwd: "/Users/a/my.app") == "-Users-a-my-app")
        let reader = SessionTranscriptReader(tailBytes: 4096)
        let s = ClaudeSession(pid: 1, sessionId: "abc", cwd: "/Users/a/my.app", status: "idle", configDir: dir.path, isAlive: true)
        let info = await reader.info(for: s)
        #expect(info?.title == "Adicionar testes ao login")   // newest wins
        #expect(info?.lastPrompt == "adicione testes")
    }

    @Test func sessionParsingReadsStatusSince() {
        let json = #"{"pid":1,"sessionId":"x","status":"idle","updatedAt":1800000060000,"statusUpdatedAt":1800000000000}"#
        let s = ClaudeAccountDiscoveryProvider.parseSession(Data(json.utf8), configDir: "/c", isAlive: { _ in true })
        #expect(s?.statusSince == Date(timeIntervalSince1970: 1_800_000_000))
        #expect(s?.isWaiting == true)
    }

    @Test func agentLinesFillTitle() {
        var e = SpeechEngine()
        var rng = SeededRNG(state: 42)
        let l = e.speak(.agentIdle, priority: 62, account: "app", agent: "Refatorar login", now: t0, rng: &rng)
        #expect(l?.text.contains("Refatorar login") == true)
        let w = e.speak(.agentWaiting, priority: 70, minutes: 5, agent: "Refatorar login", now: t0.addingTimeInterval(20), rng: &rng)
        #expect(w?.text.contains("5") == true)
    }

    @Test func elapsedFormat() {
        #expect(Elapsed.format(42) == "42s")
        #expect(Elapsed.format(192) == "3m 12s")
        #expect(Elapsed.format(3840) == "1h 04m")
    }
}

@Suite("Easter egg")
struct EasterEggTests {
    @Test func detectsLucas() {
        #expect(EasterEgg.isLucas(["Lucas Tomaz"]))
        #expect(EasterEgg.isLucas(["lucas"]))
        #expect(EasterEgg.isLucas([nil, "LÚCAS T."]))
        #expect(EasterEgg.isLucas(["Pedro", "Lucas"]))
        #expect(!EasterEgg.isLucas(["José Alberto"]))
        #expect(!EasterEgg.isLucas(["Lucasfilm", nil]))
        #expect(!EasterEgg.isLucas([]))
    }

    @Test func shownOnlyOncePersisted() async throws {
        let db = try Database.inMemory()
        try await db.migrate()
        let repo = SettingsRepository(db: db)
        var s = AppSettings()
        #expect(!s.easterEggShown)
        s.easterEggShown = true
        try await repo.save(s)
        #expect(await repo.load().easterEggShown)
    }
}
