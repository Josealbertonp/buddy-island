import Foundation

public struct SpeechLine: Equatable, Sendable {
    public var text: String
    public var category: SpeechCategory
    public var priority: Int
    public var duration: TimeInterval
}

/// Decides *whether* and *what* Clawd says. Pure logic with injectable time & randomness.
/// - ambient lines obey the frequency cooldown;
/// - event lines (alerts) bypass it but keep a short minimum gap and can't be interrupted by lower priority;
/// - recently used lines are avoided;
/// - muting silences everything.
public struct SpeechEngine: Sendable {
    public var style: PersonalityStyle
    public var frequency: SpeechFrequency
    public var muted: Bool

    public private(set) var lastAmbientAt: Date?
    public private(set) var lastSpokeAt: Date?
    public private(set) var currentPriority: Int = 0
    public private(set) var currentEndsAt: Date?
    private var recent: [String] = []
    private let recentMemory = 12
    public static let eventMinGap: TimeInterval = 4

    public init(style: PersonalityStyle = .animado, frequency: SpeechFrequency = .normal, muted: Bool = false) {
        self.style = style; self.frequency = frequency; self.muted = muted
    }

    public mutating func speak<R: RandomNumberGenerator>(
        _ category: SpeechCategory, priority: Int = 0, percentUsed: Int? = nil, minutes: Int? = nil,
        account: String? = nil, agent: String? = nil, now: Date, rng: inout R
    ) -> SpeechLine? {
        guard !muted else { return nil }
        if category.isAmbient {
            guard frequency != .off else { return nil }
            if let last = lastAmbientAt, now.timeIntervalSince(last) < frequency.ambientCooldown { return nil }
            if let ends = currentEndsAt, now < ends { return nil }
        } else {
            if let last = lastSpokeAt, now.timeIntervalSince(last) < Self.eventMinGap,
               let ends = currentEndsAt, now < ends, priority <= currentPriority { return nil }
        }

        let candidates = PhraseBook.lines(category, style: style)
            .map { PhraseBook.fill($0, percentUsed: percentUsed, minutes: minutes, account: account, agent: agent) }
            .filter { !PhraseBook.hasUnfilled($0) }
        guard !candidates.isEmpty else { return nil }
        let fresh = candidates.filter { !recent.contains($0) }
        let pool = fresh.isEmpty ? candidates : fresh
        let text = pool.randomElement(using: &rng)!

        recent.append(text)
        if recent.count > recentMemory { recent.removeFirst(recent.count - recentMemory) }
        let duration = min(9, max(3.5, Double(text.count) * 0.07))
        lastSpokeAt = now
        if category.isAmbient { lastAmbientAt = now }
        currentPriority = priority
        currentEndsAt = now.addingTimeInterval(duration)
        return SpeechLine(text: text, category: category, priority: priority, duration: duration)
    }

    public mutating func speak(_ category: SpeechCategory, priority: Int = 0, percentUsed: Int? = nil,
                               minutes: Int? = nil, account: String? = nil, agent: String? = nil, now: Date = Date()) -> SpeechLine? {
        var g = SystemRandomNumberGenerator()
        return speak(category, priority: priority, percentUsed: percentUsed, minutes: minutes, account: account, agent: agent, now: now, rng: &g)
    }
}
