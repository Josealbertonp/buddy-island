import Foundation

public enum SpeechFrequency: String, Codable, CaseIterable, Sendable {
    case off, rare, normal, chatty

    public var displayName: String {
        switch self { case .off: L("Never"); case .rare: L("Rarely"); case .normal: L("Normal"); case .chatty: L("Chatty") }
    }

    /// Minimum seconds between ambient (non-alert) lines.
    public var ambientCooldown: TimeInterval {
        switch self { case .off: .infinity; case .rare: 20 * 60; case .normal: 6 * 60; case .chatty: 90 }
    }
}

public enum PersonalityStyle: String, Codable, CaseIterable, Sendable {
    case animado, zen, sarcastico

    public var displayName: String {
        switch self { case .animado: L("Cheerful"); case .zen: L("Zen"); case .sarcastico: L("Sarcastic") }
    }
}

public enum ScreenPreference: String, Codable, CaseIterable, Sendable {
    case automatic, builtIn, main

    public var displayName: String {
        switch self { case .automatic: L("Automatic (notch first)"); case .builtIn: L("MacBook display"); case .main: L("Main display") }
    }
}

public struct MascotSettings: Codable, Hashable, Sendable {
    public var enabled: Bool = true
    public var walks: Bool = true
    public var jumps: Bool = true
    public var muted: Bool = false
    public var frequency: SpeechFrequency = .normal
    public var personality: PersonalityStyle = .animado
    public var showBubbleInCompact: Bool = true
    /// Which mascot lives in the island (nil = automatic: follows the AI in use).
    public var character: MascotCharacter?
    public init() {}
}

public struct AppSettings: Codable, Hashable, Sendable {
    public var thresholds: UsageThresholds = .default
    /// Seconds between usage refreshes. The subscription endpoint is polled gently.
    public var pollInterval: TimeInterval = 180
    public var nativeNotifications: Bool = true
    public var islandNotifications: Bool = true
    public var disabledAlerts: Set<AlertKind> = []
    public var launchAtLogin: Bool = false
    public var screen: ScreenPreference = .automatic
    public var expandOnHover: Bool = false
    public var showPercentInCompact: Bool = true
    /// Compact island shows % *used* (like Claude's /usage). Turn on to show % remaining instead.
    public var compactShowsRemaining: Bool = false
    public var hideWhenFullscreen: Bool = true
    public var extraConfigDirs: [String] = []
    /// Remind about an agent waiting for the user after these many minutes idle.
    public var agentReminderMinutes: [Int] = [5, 15]
    /// 🥚 Shown once (see EasterEgg).
    public var easterEggShown: Bool = false
    /// Interface language (System follows macOS).
    public var language: AppLanguage = .system
    /// Check GitHub Releases for new versions (every 6 h).
    public var autoCheckUpdates: Bool = true
    /// Version the user chose to skip.
    public var skippedUpdateVersion: String?
    /// First time the current pending update was seen, and the last island reminder.
    public var updateFirstSeenVersion: String?
    public var updateFirstSeenAt: Date?
    public var updateLastReminderAt: Date?
    /// Tools whose account was auto-created once (so a removed account isn't re-added).
    public var autoImportedTools: Set<AITool> = []
    /// Where Claude limits come from (status line by default — see ClaudeUsageSource).
    public var claudeUsageSource: ClaudeUsageSource = .statusLine
    public var mascot: MascotSettings = .init()

    public init() {}

    // Tolerant decoding so new fields never break stored settings.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        thresholds = (try? c.decode(UsageThresholds.self, forKey: .thresholds)) ?? d.thresholds
        pollInterval = (try? c.decode(TimeInterval.self, forKey: .pollInterval)) ?? d.pollInterval
        nativeNotifications = (try? c.decode(Bool.self, forKey: .nativeNotifications)) ?? d.nativeNotifications
        islandNotifications = (try? c.decode(Bool.self, forKey: .islandNotifications)) ?? d.islandNotifications
        disabledAlerts = (try? c.decode(Set<AlertKind>.self, forKey: .disabledAlerts)) ?? d.disabledAlerts
        launchAtLogin = (try? c.decode(Bool.self, forKey: .launchAtLogin)) ?? d.launchAtLogin
        screen = (try? c.decode(ScreenPreference.self, forKey: .screen)) ?? d.screen
        expandOnHover = (try? c.decode(Bool.self, forKey: .expandOnHover)) ?? d.expandOnHover
        showPercentInCompact = (try? c.decode(Bool.self, forKey: .showPercentInCompact)) ?? d.showPercentInCompact
        compactShowsRemaining = (try? c.decode(Bool.self, forKey: .compactShowsRemaining)) ?? d.compactShowsRemaining
        hideWhenFullscreen = (try? c.decode(Bool.self, forKey: .hideWhenFullscreen)) ?? d.hideWhenFullscreen
        extraConfigDirs = (try? c.decode([String].self, forKey: .extraConfigDirs)) ?? d.extraConfigDirs
        agentReminderMinutes = (try? c.decode([Int].self, forKey: .agentReminderMinutes)) ?? d.agentReminderMinutes
        easterEggShown = (try? c.decode(Bool.self, forKey: .easterEggShown)) ?? d.easterEggShown
        language = (try? c.decode(AppLanguage.self, forKey: .language)) ?? d.language
        autoCheckUpdates = (try? c.decode(Bool.self, forKey: .autoCheckUpdates)) ?? d.autoCheckUpdates
        skippedUpdateVersion = try? c.decode(String.self, forKey: .skippedUpdateVersion)
        updateFirstSeenVersion = try? c.decode(String.self, forKey: .updateFirstSeenVersion)
        updateFirstSeenAt = try? c.decode(Date.self, forKey: .updateFirstSeenAt)
        updateLastReminderAt = try? c.decode(Date.self, forKey: .updateLastReminderAt)
        autoImportedTools = (try? c.decode(Set<AITool>.self, forKey: .autoImportedTools)) ?? d.autoImportedTools
        claudeUsageSource = (try? c.decode(ClaudeUsageSource.self, forKey: .claudeUsageSource)) ?? d.claudeUsageSource
        mascot = (try? c.decode(MascotSettings.self, forKey: .mascot)) ?? d.mascot
    }
}
