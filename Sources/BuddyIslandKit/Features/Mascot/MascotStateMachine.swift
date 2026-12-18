import Foundation

public enum MascotState: String, CaseIterable, Sendable {
    case idle, walking, jumping, working, happy, worried, panic, tired, sleeping, wakingUp, talking

    /// Transient states return to an ambient state after `duration`; looping states don't end on their own.
    public var duration: TimeInterval? {
        switch self {
        case .jumping: 1.2
        case .happy: 3.0
        case .wakingUp: 2.4
        case .talking: 4.0
        case .panic: 5.0
        case .tired: 3.0
        case .idle, .walking, .working, .worried, .sleeping: nil
        }
    }
}

/// Bu's emotional baseline, derived from real usage.
public enum MascotMood: Equatable, Sendable {
    case chill, concerned, stressed, exhausted, unknown

    public init(level: UsageLevel) {
        switch level {
        case .green: self = .chill
        case .yellow: self = .concerned
        case .red: self = .stressed
        case .sleeping: self = .exhausted
        case .unavailable: self = .unknown
        }
    }
}

public enum MascotEvent: Equatable, Sendable {
    case alert(AlertKind)
    case clicked
    case talk(TimeInterval)
    case sessionsBusy(Bool)
}

/// Deterministic state machine for Bu's animations.
///
/// Rules:
/// - While exhausted (limit reached) Bu sleeps; the only way out is `wakingUp`, triggered by a reset.
/// - Transient states (jump, happy, panic…) play once and fall back to the mood's ambient behavior.
/// - Ambient behavior is a weighted random pick depending on mood and settings.
public struct MascotStateMachine: Sendable {
    public private(set) var state: MascotState = .idle
    public private(set) var mood: MascotMood = .unknown
    public private(set) var stateEnteredAt: Date
    public var sessionsBusy = false
    public var allowWalking = true
    public var allowJumping = true

    public init(now: Date = Date()) { stateEnteredAt = now }

    public static func isAllowed(from: MascotState, to: MascotState) -> Bool {
        if from == to { return true }
        switch from {
        case .sleeping: return to == .wakingUp || to == .talking
        case .tired: return to == .sleeping || to == .wakingUp || to == .talking
        default: return true
        }
    }

    @discardableResult
    public mutating func transition(to next: MascotState, now: Date) -> Bool {
        guard Self.isAllowed(from: state, to: next) else { return false }
        if next != state { state = next; stateEnteredAt = now }
        return true
    }

    /// Bypasses transition rules — only for previews in settings.
    public mutating func forceState(_ next: MascotState, now: Date) {
        state = next
        stateEnteredAt = now
    }

    /// Mood changes drive the big transitions (falling asleep / waking up).
    public mutating func setMood(_ newMood: MascotMood, now: Date) {
        let old = mood
        mood = newMood
        if newMood == .exhausted, old != .exhausted {
            transition(to: .tired, now: now)
        } else if old == .exhausted, newMood != .exhausted {
            transition(to: .wakingUp, now: now)
        } else if newMood == .stressed, old != .stressed, state != .sleeping {
            transition(to: .worried, now: now)
        }
    }

    public mutating func handle(_ event: MascotEvent, now: Date) {
        switch event {
        case .alert(let kind):
            switch kind {
            case .limitReached: transition(to: .tired, now: now)
            case .resetCompleted:
                if state == .sleeping || state == .tired { transition(to: .wakingUp, now: now) }
                else { transition(to: .happy, now: now) }
            case .usage90, .remaining20, .reset5min, .authFailed: if state != .sleeping { transition(to: .panic, now: now) }
            case .usage80, .weeklyNear, .disconnected: if state != .sleeping { transition(to: .worried, now: now) }
            case .lowUsageResetSoon, .reset30min, .agentIdle: if state != .sleeping { transition(to: .jumping, now: now) }
            case .agentWaiting: if state != .sleeping { transition(to: .talking, now: now) }
            }
        case .clicked:
            if state == .sleeping { transition(to: .talking, now: now) }
            else if allowJumping { transition(to: .jumping, now: now) }
        case .talk:
            if state != .sleeping { transition(to: .talking, now: now) }
        case .sessionsBusy(let busy):
            sessionsBusy = busy
        }
    }

    /// Called periodically. Ends transient states and picks the next ambient behavior.
    public mutating func tick<R: RandomNumberGenerator>(now: Date, rng: inout R) {
        let elapsed = now.timeIntervalSince(stateEnteredAt)
        if let d = state.duration, elapsed < d { return }

        switch state {
        case .tired:
            if mood == .exhausted { transition(to: .sleeping, now: now) } else { transition(to: .idle, now: now) }
            return
        case .wakingUp:
            transition(to: .happy, now: now); return
        case .sleeping:
            if mood != .exhausted { transition(to: .wakingUp, now: now) }
            return
        case .talking where mood == .exhausted:
            transition(to: .sleeping, now: now); return
        default: break
        }

        // Looping ambient states get re-rolled every few seconds.
        if state.duration == nil && elapsed < ambientDwell(state) { return }
        transition(to: pickAmbient(rng: &rng), now: now)
    }

    public mutating func tick(now: Date = Date()) {
        var g = SystemRandomNumberGenerator()
        tick(now: now, rng: &g)
    }

    private func ambientDwell(_ s: MascotState) -> TimeInterval {
        switch s {
        case .walking: 6
        case .working: 12
        case .worried: 8
        default: 5
        }
    }

    func pickAmbient<R: RandomNumberGenerator>(rng: inout R) -> MascotState {
        if mood == .exhausted { return .sleeping }
        var weights: [(MascotState, Int)]
        switch mood {
        case .chill, .unknown: weights = [(.idle, 4), (.walking, 4), (.jumping, 1), (.working, 2)]
        case .concerned: weights = [(.idle, 3), (.walking, 3), (.working, 3), (.worried, 2)]
        case .stressed: weights = [(.worried, 4), (.panic, 2), (.working, 2), (.idle, 1)]
        case .exhausted: weights = [(.sleeping, 1)]
        }
        if sessionsBusy { weights = weights.map { $0.0 == .working ? ($0.0, $0.1 + 4) : $0 } }
        if !allowWalking { weights.removeAll { $0.0 == .walking } }
        if !allowJumping { weights.removeAll { $0.0 == .jumping } }
        let total = weights.reduce(0) { $0 + $1.1 }
        guard total > 0 else { return .idle }
        var roll = Int.random(in: 0..<total, using: &rng)
        for (s, w) in weights {
            if roll < w { return s }
            roll -= w
        }
        return .idle
    }
}
