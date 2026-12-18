import Foundation

/// Pure, deterministic alert rules. Given the previous and current state of an account it
/// returns the alerts that should fire *now*. Dedup keys include the window's reset time, so
/// each alert fires at most once per limit cycle — even across restarts (keys are persisted).
public struct AlertEngine: Sendable {
    public init() {}

    public struct Input: Sendable {
        public var account: Account
        public var previous: SubscriptionUsage?
        public var current: SubscriptionUsage?
        public var previousStatus: ConnectionStatus
        public var status: ConnectionStatus
        public var now: Date
        public var thresholds: UsageThresholds

        public init(account: Account, previous: SubscriptionUsage?, current: SubscriptionUsage?,
                    previousStatus: ConnectionStatus, status: ConnectionStatus, now: Date,
                    thresholds: UsageThresholds = .default) {
            self.account = account; self.previous = previous; self.current = current
            self.previousStatus = previousStatus; self.status = status; self.now = now; self.thresholds = thresholds
        }
    }

    /// Candidates grouped by "slot" (window or connection). Only the highest-priority new alert of
    /// each slot is shown, but every candidate is marked as fired so lower ones don't pop later
    /// for the same condition.
    public func evaluate(_ input: Input, alreadyFired: Set<String>, disabled: Set<AlertKind> = []) -> (alerts: [IslandAlert], firedKeys: Set<String>) {
        var slots: [String: [IslandAlert]] = [:]
        let acct = input.account

        func make(_ kind: AlertKind, _ window: UsageWindow?, cycle: String, title: String, message: String) -> IslandAlert {
            let wkey = window?.kind.storageKey
            let key = [acct.id.uuidString, kind.rawValue, wkey ?? "-", cycle].joined(separator: "|")
            let minutes = window?.resetsAt.map { Int(ceil($0.timeIntervalSince(input.now) / 60)) }
            return IslandAlert(accountId: acct.id, accountName: acct.name, kind: kind, windowKey: wkey, title: title,
                               message: message, createdAt: input.now, dedupKey: key,
                               percentUsed: window.map { Int(($0.utilization * 100).rounded()) }, minutesToReset: minutes)
        }

        if let current = input.current {
            for w in current.windows where w.kind == .session || w.kind == .weekly {
                let cycle = w.resetsAt.map { String(Int($0.timeIntervalSince1970 / 60)) } ?? "nocycle"
                let pct = Int((w.utilization * 100).rounded())
                let name = w.kind.displayName
                var list: [IslandAlert] = []

                if w.isExhausted {
                    list.append(make(.limitReached, w, cycle: cycle, title: "Limite atingido — \(name)",
                                     message: "\(acct.name): limite \(name.lowercased()) atingido." + resetSuffix(w, input.now)))
                } else if w.kind == .session {
                    if w.utilization >= 0.9 {
                        list.append(make(.usage90, w, cycle: cycle, title: "90% da sessão usada", message: "\(acct.name) já usou \(pct)% da sessão."))
                    }
                    if w.utilization >= 0.8 {
                        list.append(make(.usage80, w, cycle: cycle, title: "80% da sessão usada", message: "\(acct.name) está em \(pct)% da sessão."))
                    }
                    if w.remaining < input.thresholds.redBelow - 1e-9 {
                        list.append(make(.remaining20, w, cycle: cycle, title: "Restam \(100 - pct)% da sessão",
                                         message: "\(acct.name): pouco limite restante." + resetSuffix(w, input.now)))
                    }
                    if let reset = w.resetsAt {
                        let mins = reset.timeIntervalSince(input.now) / 60
                        if mins > 0 && mins <= 5 {
                            list.append(make(.reset5min, w, cycle: cycle, title: "Sessão reseta em \(Int(ceil(mins))) min",
                                             message: "\(acct.name): o limite da sessão renova em instantes."))
                        } else if mins > 5 && mins <= 30 {
                            if w.utilization < 0.25 {
                                list.append(make(.lowUsageResetSoon, w, cycle: cycle, title: "Sessão quase sem uso",
                                                 message: "\(acct.name) usou só \(pct)% e a sessão reseta em \(Int(ceil(mins))) min."))
                            }
                            list.append(make(.reset30min, w, cycle: cycle, title: "Sessão reseta em \(Int(ceil(mins))) min",
                                             message: "\(acct.name): reset da sessão se aproximando."))
                        }
                    }
                } else if w.kind == .weekly, w.utilization >= 0.8 {
                    list.append(make(.weeklyNear, w, cycle: cycle, title: "Limite semanal em \(pct)%",
                                     message: "\(acct.name) está perto do limite semanal." + resetSuffix(w, input.now)))
                }

                // Reset completed: previous cycle was exhausted (or its reset time passed) and a new cycle began.
                if let prev = input.previous?.window(w.kind), let prevReset = prev.resetsAt,
                   prevReset <= input.now, (w.resetsAt ?? .distantPast) > prevReset, w.utilization < prev.utilization,
                   prev.utilization >= 0.5 {
                    list.append(make(.resetCompleted, prev, cycle: String(Int(prevReset.timeIntervalSince1970 / 60)),
                                     title: "Limite renovado — \(name)", message: "\(acct.name): \(name.lowercased()) resetou. Tudo liberado!"))
                }
                slots[w.kind.storageKey] = list
            }
        }

        // Connection problems: fire on transition only.
        if input.status != input.previousStatus {
            let day = String(Int(input.now.timeIntervalSince1970 / 3600))
            switch input.status {
            case .authFailed, .expiredToken:
                slots["conn"] = [make(.authFailed, nil, cycle: day, title: "Falha de autenticação",
                                      message: input.status == .expiredToken
                                        ? "\(acct.name): o token do Claude Code expirou. Abra o Claude Code para renovar."
                                        : "\(acct.name): credencial recusada pelo servidor.")]
            case .disconnected where input.previousStatus == .connected:
                slots["conn"] = [make(.disconnected, nil, cycle: day, title: "Conta desconectada",
                                      message: "\(acct.name): não foi possível consultar o uso.")]
            default: break
            }
        }

        var shown: [IslandAlert] = []
        var fired = Set<String>()
        for (_, list) in slots {
            let fresh = list.filter { !alreadyFired.contains($0.dedupKey) && !disabled.contains($0.kind) }
            fired.formUnion(list.map(\.dedupKey).filter { !alreadyFired.contains($0) })
            if let top = fresh.max(by: { $0.kind.priority < $1.kind.priority }) { shown.append(top) }
        }
        return (shown.sorted { $0.kind.priority > $1.kind.priority }, fired)
    }

    private func resetSuffix(_ w: UsageWindow, _ now: Date) -> String {
        guard let r = w.resetsAt, r > now else { return "" }
        return " Reset em \(Countdown.format(r.timeIntervalSince(now)))."
    }
}

public enum Countdown {
    /// "2h 05m", "12 min", "45 s".
    public static func format(_ interval: TimeInterval) -> String {
        let s = max(0, Int(interval))
        if s >= 86400 { return "\(s / 86400)d \((s % 86400) / 3600)h" }
        if s >= 3600 { return String(format: "%dh %02dm", s / 3600, (s % 3600) / 60) }
        if s >= 60 { return "\(Int(ceil(Double(s) / 60))) min" }
        return "\(s) s"
    }
}
