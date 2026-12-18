import Foundation

/// A Claude Code session detected on this Mac (from `<configDir>/sessions/<pid>.json`).
public struct ClaudeSession: Identifiable, Hashable, Sendable {
    public var id: String { "\(configDir)#\(pid)" }
    public var pid: Int32
    public var sessionId: String?
    public var name: String?
    public var cwd: String?
    public var status: String?
    public var kind: String?
    public var entrypoint: String?
    public var version: String?
    public var startedAt: Date?
    public var updatedAt: Date?
    /// When the current `status` began (Claude Code's `statusUpdatedAt`).
    public var statusSince: Date?
    /// AI-generated session title from the transcript (`ai-title` record), when available.
    public var title: String?
    /// Last prompt the user sent (shown only as a tooltip).
    public var lastPrompt: String?
    public var configDir: String
    /// Account this config dir maps to, when known.
    public var accountId: UUID?
    public var isAlive: Bool
    /// Which AI tool runs this agent.
    public var tool: AITool

    public init(pid: Int32, sessionId: String? = nil, name: String? = nil, cwd: String? = nil, status: String? = nil,
                kind: String? = nil, entrypoint: String? = nil, version: String? = nil, startedAt: Date? = nil,
                updatedAt: Date? = nil, statusSince: Date? = nil, title: String? = nil, lastPrompt: String? = nil,
                configDir: String, accountId: UUID? = nil, isAlive: Bool, tool: AITool = .claude) {
        self.pid = pid; self.sessionId = sessionId; self.name = name; self.cwd = cwd; self.status = status
        self.kind = kind; self.entrypoint = entrypoint; self.version = version; self.startedAt = startedAt
        self.updatedAt = updatedAt; self.statusSince = statusSince; self.title = title; self.lastPrompt = lastPrompt
        self.configDir = configDir; self.accountId = accountId; self.isAlive = isAlive; self.tool = tool
    }

    public var displayStatus: String {
        switch status {
        case "busy": L("Working")
        case "idle": L("Idle")
        case "waiting": L("Needs your input")
        case "shell": "Shell"
        case nil: L("Unknown")
        case let s?: s.capitalized
        }
    }

    /// Claude is actively working (thinking, running tools or a shell command).
    public var isWorking: Bool { isAlive && (status == "busy" || status == "shell") }
    /// Finished its turn and is waiting for the user.
    /// Waiting for the user: turn finished ("idle") or blocked on input/permission ("waiting").
    public var isWaiting: Bool { isAlive && (status == "idle" || status == "waiting") }

    /// Best human-readable label: AI title → session name → project folder.
    public var displayTitle: String {
        if let t = title?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty { return t }
        if let n = name, !n.isEmpty, !n.hasPrefix(projectName.lowercased()) { return n }
        return projectName
    }

    public var projectName: String {
        guard let cwd else { return name ?? L("Session %@", "\(pid)") }
        return URL(fileURLWithPath: cwd).lastPathComponent
    }
}

/// A Claude Code configuration discovered on disk (read-only).
public struct DiscoveredConfig: Hashable, Sendable {
    public var configDir: String
    public var profilePath: String
    public var keychainService: String
    public var hasKeychainItem: Bool
    public var hasCredentialsFile: Bool
    public var email: String?
    public var displayName: String?
    public var organizationName: String?
    public var accountUUID: String?
    public var kind: AccountKind

    public init(configDir: String, profilePath: String, keychainService: String, hasKeychainItem: Bool,
                hasCredentialsFile: Bool, email: String?, displayName: String?, organizationName: String?,
                accountUUID: String?, kind: AccountKind) {
        self.configDir = configDir; self.profilePath = profilePath; self.keychainService = keychainService
        self.hasKeychainItem = hasKeychainItem; self.hasCredentialsFile = hasCredentialsFile; self.email = email
        self.displayName = displayName; self.organizationName = organizationName
        self.accountUUID = accountUUID; self.kind = kind
    }

    public var hasCredential: Bool { hasKeychainItem || hasCredentialsFile }
}

/// A `~/.config/claude/<name>.token` file. Discovery only looks at names/permissions, never content.
public struct DiscoveredTokenFile: Hashable, Sendable {
    public var name: String
    public var path: String
    /// False when the file is readable by group/others (should be chmod 600).
    public var permissionsOK: Bool
    public init(name: String, path: String, permissionsOK: Bool) {
        self.name = name; self.path = path; self.permissionsOK = permissionsOK
    }
}
