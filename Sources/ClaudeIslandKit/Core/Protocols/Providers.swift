import Foundation

/// Errors shared by all usage providers. Messages never include secrets.
public enum ProviderError: Error, Equatable, Sendable, LocalizedError {
    case noCredential
    case expiredToken
    case unauthorized
    case rateLimited(retryAfter: TimeInterval?)
    case network(String)
    case badResponse(Int)
    case decoding(String)
    case unsupported

    public var errorDescription: String? {
        switch self {
        case .noCredential: "Nenhuma credencial encontrada para esta conta."
        case .expiredToken: "O token OAuth expirou. Abra o Claude Code para renová-lo."
        case .unauthorized: "Credencial recusada pelo servidor."
        case .rateLimited: "Muitas consultas; tentando novamente mais tarde."
        case .network(let m): "Erro de rede: \(m)"
        case .badResponse(let code): "Resposta inesperada do servidor (HTTP \(code))."
        case .decoding(let m): "Formato de resposta desconhecido: \(m)"
        case .unsupported: "Este tipo de conta não oferece esse dado."
        }
    }

    public var connectionStatus: ConnectionStatus {
        switch self {
        case .noCredential: .unavailable
        case .expiredToken: .expiredToken
        case .unauthorized: .authFailed
        case .rateLimited: .rateLimited
        case .network: .disconnected
        case .badResponse, .decoding, .unsupported: .unavailable
        }
    }
}

/// Subscription (Pro/Max/Team) usage: 5h session + weekly limits.
public protocol SubscriptionUsageProviding: Sendable {
    func fetchUsage(for account: Account) async throws -> SubscriptionUsage
}

/// API usage (tokens + cost). Never mixed with subscription limits.
public protocol APIUsageProviding: Sendable {
    func fetchUsage(for account: Account, days: Int) async throws -> APIUsage
}

/// Read-only discovery of local Claude Code configurations and sessions.
public protocol AccountDiscoveryProviding: Sendable {
    func discoverConfigs(extraDirs: [String]) async -> [DiscoveredConfig]
    func scanSessions(configDirs: [String]) async -> [ClaudeSession]
    func discoverTokenFiles() async -> [DiscoveredTokenFile]
}

/// Injectable time source for deterministic tests.
public protocol Clock: Sendable {
    var now: Date { get }
}

public struct SystemClock: Clock {
    public init() {}
    public var now: Date { Date() }
}
