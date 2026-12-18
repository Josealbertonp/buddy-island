import Foundation

public enum AlertKind: String, Codable, CaseIterable, Sendable {
    case usage80, usage90, remaining20
    case reset30min, reset5min, lowUsageResetSoon
    case limitReached, resetCompleted
    case weeklyNear
    case disconnected, authFailed
    case agentIdle, agentWaiting

    /// Higher wins when several alerts are produced at once.
    public var priority: Int {
        switch self {
        case .limitReached: 100
        case .authFailed: 90
        case .disconnected: 85
        case .resetCompleted: 80
        case .agentIdle: 62
        case .usage90: 70
        case .usage80: 60
        case .remaining20: 58
        case .reset5min: 55
        case .weeklyNear: 50
        case .agentWaiting: 48
        case .lowUsageResetSoon: 45
        case .reset30min: 40
        }
    }

    public var displayName: String {
        switch self {
        case .usage80: "80% de consumo"
        case .usage90: "90% de consumo"
        case .remaining20: "20% restante"
        case .reset30min: "30 min para o reset"
        case .reset5min: "5 min para o reset"
        case .lowUsageResetSoon: "Pouco uso e reset próximo"
        case .limitReached: "Limite atingido"
        case .resetCompleted: "Reset concluído"
        case .weeklyNear: "Limite semanal próximo"
        case .disconnected: "Conta desconectada"
        case .authFailed: "Falha de autenticação"
        case .agentIdle: "Agente terminou (ficou ocioso)"
        case .agentWaiting: "Agente esperando há um tempo"
        }
    }

    public var symbol: String {
        switch self {
        case .usage80, .usage90, .remaining20, .weeklyNear: "gauge.with.dots.needle.67percent"
        case .reset30min, .reset5min, .lowUsageResetSoon: "timer"
        case .limitReached: "moon.zzz.fill"
        case .resetCompleted: "sunrise.fill"
        case .disconnected: "wifi.slash"
        case .authFailed: "lock.trianglebadge.exclamationmark"
        case .agentIdle: "checkmark.circle.fill"
        case .agentWaiting: "hourglass"
        }
    }
}

public struct IslandAlert: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var accountId: UUID
    public var accountName: String
    public var kind: AlertKind
    public var windowKey: String?
    public var title: String
    public var message: String
    public var createdAt: Date
    public var dedupKey: String
    /// Values used to fill personality lines.
    public var percentUsed: Int?
    public var minutesToReset: Int?
    /// Agent alerts: session title (for Clawd's lines) and minutes idle / worked.
    public var subject: String?
    public var minutes: Int?

    public init(id: UUID = UUID(), accountId: UUID, accountName: String, kind: AlertKind, windowKey: String?,
                title: String, message: String, createdAt: Date, dedupKey: String,
                percentUsed: Int? = nil, minutesToReset: Int? = nil, subject: String? = nil, minutes: Int? = nil) {
        self.id = id; self.accountId = accountId; self.accountName = accountName; self.kind = kind
        self.windowKey = windowKey; self.title = title; self.message = message; self.createdAt = createdAt
        self.dedupKey = dedupKey; self.percentUsed = percentUsed; self.minutesToReset = minutesToReset
        self.subject = subject; self.minutes = minutes
    }
}
