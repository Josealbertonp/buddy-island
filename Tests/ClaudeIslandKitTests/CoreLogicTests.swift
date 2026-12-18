import Foundation
import Testing
@testable import ClaudeIslandKit

/// Deterministic RNG for repeatable tests.
struct SeededRNG: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

@Suite("Usage thresholds")
struct ThresholdTests {
    let t = UsageThresholds.default
    func w(_ u: Double) -> UsageWindow { UsageWindow(kind: .session, utilization: u, resetsAt: nil) }

    @Test func levels() {
        #expect(t.level(for: nil) == .unavailable)
        #expect(t.level(for: w(0.10)) == .green)
        #expect(t.level(for: w(0.50)) == .yellow)   // exactly 50% remaining → not "more than 50%"
        #expect(t.level(for: w(0.70)) == .yellow)
        #expect(t.level(for: w(0.80)) == .yellow)   // exactly 20% remaining → not "less than 20%"
        #expect(t.level(for: w(0.85)) == .red)
        #expect(t.level(for: w(1.0)) == .sleeping)
        #expect(t.level(for: w(1.2)) == .sleeping)
    }

    @Test func configurable() {
        let custom = UsageThresholds(greenAbove: 0.7, redBelow: 0.3)
        #expect(custom.level(for: w(0.35)) == .yellow)
        #expect(custom.level(for: w(0.25)) == .green)
        #expect(custom.level(for: w(0.75)) == .red)
    }

    @Test func worstLevelAcrossWindows() {
        let u = SubscriptionUsage(fetchedAt: Date(), windows: [w(0.1), UsageWindow(kind: .weekly, utilization: 0.9, resetsAt: nil)])
        #expect(t.worstLevel(u) == .red)
        #expect(t.worstLevel(nil) == .unavailable)
    }
}

@Suite("Alert engine")
struct AlertEngineTests {
    let engine = AlertEngine()
    let account = Account(name: "Pro")
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func usage(_ s: Double, reset: TimeInterval = 3600, weekly: Double = 0.1) -> SubscriptionUsage {
        SubscriptionUsage(fetchedAt: now, windows: [
            UsageWindow(kind: .session, utilization: s, resetsAt: now.addingTimeInterval(reset)),
            UsageWindow(kind: .weekly, utilization: weekly, resetsAt: now.addingTimeInterval(5 * 86400)),
        ])
    }

    func run(_ cur: SubscriptionUsage?, prev: SubscriptionUsage? = nil, fired: Set<String> = [],
             prevStatus: ConnectionStatus = .connected, status: ConnectionStatus = .connected, at: Date? = nil) -> ([IslandAlert], Set<String>) {
        let r = engine.evaluate(.init(account: account, previous: prev, current: cur, previousStatus: prevStatus,
                                      status: status, now: at ?? now), alreadyFired: fired)
        return (r.alerts, r.firedKeys)
    }

    @Test func noAlertWhenCalm() {
        #expect(run(usage(0.3)).0.isEmpty)
    }

    @Test func eightyThenNinetyFireOncePerCycle() {
        let (a1, k1) = run(usage(0.82))
        #expect(a1.map(\.kind) == [.usage80])
        // Same state again → nothing new.
        #expect(run(usage(0.83), fired: k1).0.isEmpty)
        // Crossing 90% → one new alert.
        let (a2, k2) = run(usage(0.91), fired: k1)
        #expect(a2.map(\.kind) == [.usage90])
        #expect(run(usage(0.95), fired: k1.union(k2)).0.isEmpty)
    }

    @Test func eightyWinsOverOverlappingRemaining20() {
        let (a, keys) = run(usage(0.85))
        #expect(a.map(\.kind) == [.usage80])
        #expect(keys.count == 2) // both marked as fired so "20% remaining" doesn't pop later
    }

    @Test func remaining20FiresAloneWithCustomThreshold() {
        let r = engine.evaluate(.init(account: account, previous: nil, current: usage(0.72), previousStatus: .connected,
                                      status: .connected, now: now, thresholds: UsageThresholds(greenAbove: 0.5, redBelow: 0.3)),
                                alreadyFired: [])
        #expect(r.alerts.map(\.kind) == [.remaining20])
    }

    @Test func limitReachedIsTopPriority() {
        let (a, _) = run(usage(1.0))
        #expect(a.first?.kind == .limitReached)
    }

    @Test func resetCountdowns() {
        #expect(run(usage(0.5, reset: 25 * 60)).0.map(\.kind) == [.reset30min])
        #expect(run(usage(0.5, reset: 4 * 60)).0.map(\.kind) == [.reset5min])
        #expect(run(usage(0.5, reset: 50 * 60)).0.isEmpty)
    }

    @Test func lowUsageAndResetSoon() {
        let (a, _) = run(usage(0.1, reset: 28 * 60))
        #expect(a.map(\.kind) == [.lowUsageResetSoon])
        #expect(a.first?.percentUsed == 10)
        #expect(a.first?.minutesToReset == 28)
    }

    @Test func resetCompletedDetected() {
        let prev = SubscriptionUsage(fetchedAt: now.addingTimeInterval(-600), windows: [
            UsageWindow(kind: .session, utilization: 1.0, resetsAt: now.addingTimeInterval(-60)),
        ])
        let cur = SubscriptionUsage(fetchedAt: now, windows: [
            UsageWindow(kind: .session, utilization: 0.02, resetsAt: now.addingTimeInterval(5 * 3600)),
        ])
        let (a, _) = run(cur, prev: prev)
        #expect(a.contains { $0.kind == .resetCompleted })
    }

    @Test func weeklyNear() {
        #expect(run(usage(0.2, weekly: 0.85)).0.map(\.kind) == [.weeklyNear])
    }

    @Test func connectionTransitions() {
        #expect(run(nil, prevStatus: .connected, status: .authFailed).0.map(\.kind) == [.authFailed])
        #expect(run(nil, prevStatus: .connected, status: .expiredToken).0.map(\.kind) == [.authFailed])
        #expect(run(nil, prevStatus: .connected, status: .disconnected).0.map(\.kind) == [.disconnected])
        #expect(run(nil, prevStatus: .authFailed, status: .authFailed).0.isEmpty)
    }

    @Test func disabledKindsAreSuppressed() {
        let r = engine.evaluate(.init(account: account, previous: nil, current: usage(0.82), previousStatus: .connected,
                                      status: .connected, now: now), alreadyFired: [], disabled: [.usage80, .remaining20])
        #expect(r.alerts.isEmpty)
    }

    @Test func newCycleRefires() {
        let (_, k1) = run(usage(0.82, reset: 3600))
        // New window (different reset time) → 80% fires again.
        let (a2, _) = run(usage(0.82, reset: 5 * 3600 + 3600), fired: k1)
        #expect(a2.map(\.kind) == [.usage80])
    }

    @Test func countdownFormat() {
        #expect(Countdown.format(45) == "45 s")
        #expect(Countdown.format(10 * 60) == "10 min")
        #expect(Countdown.format(2 * 3600 + 5 * 60) == "2h 05m")
        #expect(Countdown.format(3 * 86400 + 4 * 3600) == "3d 4h")
    }
}

@Suite("Speech engine")
struct SpeechEngineTests {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func ambientCooldownRespected() {
        var e = SpeechEngine(frequency: .normal)
        var rng = SeededRNG(state: 1)
        #expect(e.speak(.normal, now: t0, rng: &rng) != nil)
        #expect(e.speak(.normal, now: t0.addingTimeInterval(60), rng: &rng) == nil)
        #expect(e.speak(.normal, now: t0.addingTimeInterval(SpeechFrequency.normal.ambientCooldown + 1), rng: &rng) != nil)
    }

    @Test func alertsBypassAmbientCooldown() {
        var e = SpeechEngine(frequency: .rare)
        var rng = SeededRNG(state: 2)
        _ = e.speak(.normal, now: t0, rng: &rng)
        #expect(e.speak(.usage90, priority: 70, percentUsed: 91, now: t0.addingTimeInterval(10), rng: &rng) != nil)
    }

    @Test func higherPriorityInterrupts() {
        var e = SpeechEngine()
        var rng = SeededRNG(state: 3)
        _ = e.speak(.usage80, priority: 60, percentUsed: 80, now: t0, rng: &rng)
        #expect(e.speak(.reset30min, priority: 40, minutes: 20, now: t0.addingTimeInterval(1), rng: &rng) == nil)
        #expect(e.speak(.limitReached, priority: 100, now: t0.addingTimeInterval(1), rng: &rng) != nil)
    }

    @Test func mutedAndOff() {
        var muted = SpeechEngine(muted: true)
        var rng = SeededRNG(state: 4)
        #expect(muted.speak(.limitReached, priority: 100, now: t0, rng: &rng) == nil)
        var off = SpeechEngine(frequency: .off)
        #expect(off.speak(.normal, now: t0, rng: &rng) == nil)
        #expect(off.speak(.limitReached, priority: 100, now: t0, rng: &rng) != nil) // events still speak
    }

    @Test func avoidsRepetition() {
        var e = SpeechEngine(frequency: .chatty)
        var rng = SeededRNG(state: 5)
        var seen: [String] = []
        for i in 0..<5 {
            if let l = e.speak(.normal, now: t0.addingTimeInterval(Double(i) * 200), rng: &rng) { seen.append(l.text) }
        }
        #expect(seen.count == 5)
        #expect(Set(seen).count == seen.count)
    }

    @Test func placeholdersFilled() {
        var e = SpeechEngine()
        var rng = SeededRNG(state: 6)
        let l = e.speak(.lowUsageResetSoon, priority: 45, percentUsed: 10, minutes: 30, now: t0, rng: &rng)
        #expect(l != nil)
        #expect(!(l?.text.contains("{") ?? true))
    }

    @Test func phraseBookIsRich() {
        #expect(PhraseBook.totalLineCount >= 100)
        for c in SpeechCategory.allCases {
            #expect(!PhraseBook.lines(c, style: .animado).isEmpty, "category with no lines: \(c)")
        }
        #expect(PhraseBook.lines(.usage90, style: .animado).contains("LAST CHANCE, BOSS!"))
    }
}

@Suite("Clawd state machine")
struct ClawdStateMachineTests {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func fallsAsleepWhenExhaustedAndWakesOnReset() {
        var m = ClawdStateMachine(now: t0)
        var rng = SeededRNG(state: 7)
        m.setMood(.chill, now: t0)
        m.setMood(.exhausted, now: t0)
        #expect(m.state == .tired)
        m.tick(now: t0.addingTimeInterval(4), rng: &rng)
        #expect(m.state == .sleeping)
        // Ambient ticks never leave sleep while exhausted.
        for i in 1...20 { m.tick(now: t0.addingTimeInterval(4 + Double(i) * 10), rng: &rng) }
        #expect(m.state == .sleeping)
        let moved = m.transition(to: .walking, now: t0.addingTimeInterval(300))
        #expect(!moved)
        // Reset → waking up → happy.
        m.setMood(.chill, now: t0.addingTimeInterval(400))
        #expect(m.state == .wakingUp)
        m.tick(now: t0.addingTimeInterval(403), rng: &rng)
        #expect(m.state == .happy)
    }

    @Test func transientStatesReturnToAmbient() {
        var m = ClawdStateMachine(now: t0)
        var rng = SeededRNG(state: 8)
        m.setMood(.chill, now: t0)
        m.handle(.clicked, now: t0)
        #expect(m.state == .jumping)
        m.tick(now: t0.addingTimeInterval(2), rng: &rng)
        #expect([.idle, .walking, .jumping, .working].contains(m.state))
    }

    @Test func alertsDriveEmotions() {
        var m = ClawdStateMachine(now: t0)
        m.handle(.alert(.usage90), now: t0)
        #expect(m.state == .panic)
        m.handle(.alert(.resetCompleted), now: t0)
        #expect(m.state == .happy)
        m.handle(.alert(.limitReached), now: t0)
        #expect(m.state == .tired)
    }

    @Test func settingsRestrictAmbient() {
        var m = ClawdStateMachine(now: t0)
        m.allowWalking = false
        m.allowJumping = false
        var rng = SeededRNG(state: 9)
        for _ in 0..<200 {
            let s = m.pickAmbient(rng: &rng)
            #expect(s != .walking && s != .jumping)
        }
    }

    @Test func busySessionsFavorWorking() {
        var m = ClawdStateMachine(now: t0)
        m.setMood(.chill, now: t0)
        m.handle(.sessionsBusy(true), now: t0)
        var rng = SeededRNG(state: 10)
        let picks = (0..<500).map { _ in m.pickAmbient(rng: &rng) }
        #expect(picks.filter { $0 == .working }.count > picks.filter { $0 == .idle }.count)
    }
}
