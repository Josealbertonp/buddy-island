import Foundation

/// Something worth telling the user about a Claude Code agent.
public enum AgentEvent: Equatable, Sendable {
    /// Agent finished its turn (busy → idle). `workedFor` is how long it had been working, if known.
    case becameIdle(sessionKey: String, title: String, project: String, workedFor: TimeInterval?, accountId: UUID?)
    /// Agent has been waiting for the user for `minutes`.
    case stillWaiting(sessionKey: String, title: String, project: String, minutes: Int, accountId: UUID?)
}

/// Pure state machine over successive session scans. Only *observed* transitions produce events,
/// so agents that were already idle when the app started don't trigger alerts.
public struct AgentActivityTracker: Sendable {
    struct Entry: Sendable {
        var working: Bool
        var workingSince: Date?
        var idleSince: Date?
        var remindersFired: Set<Int> = []
        var sawWorking: Bool
    }

    private var entries: [String: Entry] = [:]
    public var reminderMinutes: [Int]

    public init(reminderMinutes: [Int] = [5, 15]) { self.reminderMinutes = reminderMinutes }

    public mutating func update(sessions: [ClaudeSession], now: Date) -> [AgentEvent] {
        var events: [AgentEvent] = []
        var seen = Set<String>()
        for s in sessions where s.isAlive {
            let key = s.sessionId ?? s.id
            seen.insert(key)
            let since = s.statusSince ?? now
            guard var e = entries[key] else {
                // First sighting: remember state, no event.
                entries[key] = Entry(working: s.isWorking, workingSince: s.isWorking ? since : nil,
                                     idleSince: s.isWaiting ? since : nil, sawWorking: s.isWorking)
                continue
            }
            if s.isWorking && !e.working {
                e.working = true; e.workingSince = since; e.idleSince = nil; e.remindersFired = []; e.sawWorking = true
            } else if s.isWaiting && e.working {
                let worked = e.workingSince.map { max(0, since.timeIntervalSince($0)) }
                e.working = false; e.idleSince = since; e.remindersFired = []
                events.append(.becameIdle(sessionKey: key, title: s.displayTitle, project: s.projectName, workedFor: worked, accountId: s.accountId))
            } else if s.isWaiting, e.sawWorking, let idle = e.idleSince {
                // Reminders only for agents we saw finishing (not ones idle since before launch).
                let mins = Int(now.timeIntervalSince(idle) / 60)
                for r in reminderMinutes.sorted() where mins >= r && !e.remindersFired.contains(r) {
                    e.remindersFired.insert(r)
                    if r == reminderMinutes.filter({ mins >= $0 }).max() {
                        events.append(.stillWaiting(sessionKey: key, title: s.displayTitle, project: s.projectName, minutes: r, accountId: s.accountId))
                    }
                }
            }
            entries[key] = e
        }
        entries = entries.filter { seen.contains($0.key) }
        return events
    }
}
