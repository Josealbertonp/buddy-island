import Foundation
import Observation

/// Live state of one account. Usage is nil when unavailable — never simulated.
public struct AccountState: Sendable, Equatable {
    public var status: ConnectionStatus = .unknown
    public var usage: SubscriptionUsage?
    public var apiUsage: APIUsage?
    public var lastAttempt: Date?
    public var lastError: String?
    public var nextAllowedFetch: Date = .distantPast

    public var lastUpdated: Date? { usage?.fetchedAt ?? apiUsage?.fetchedAt }
}

/// Composition root for data: accounts, usage polling, sessions, alerts and settings.
@MainActor
@Observable
public final class AppModel {
    public private(set) var accounts: [Account] = []
    public private(set) var states: [UUID: AccountState] = [:]
    public private(set) var sessions: [ClaudeSession] = []
    public private(set) var discovered: [DiscoveredConfig] = []
    public private(set) var discoveredTokenFiles: [DiscoveredTokenFile] = []
    public private(set) var recentAlerts: [IslandAlert] = []
    public private(set) var isRefreshing = false
    public private(set) var now = Date()
    public var settings: AppSettings = AppSettings() {
        didSet {
            guard settings != oldValue else { return }
            let s = settings
            Task { try? await settingsRepo.save(s) }
            onSettingsChanged?(s)
        }
    }

    /// Hooks for the UI layer (island, mascot, notifications).
    /// GitHub Releases update checker/installer.
    @ObservationIgnored public let updates = UpdateController()
    @ObservationIgnored public var onAlert: ((IslandAlert) -> Void)?
    @ObservationIgnored public var onSettingsChanged: ((AppSettings) -> Void)?
    @ObservationIgnored public var onStateChanged: (() -> Void)?

    @ObservationIgnored private let subscriptionProvider: SubscriptionUsageProviding
    @ObservationIgnored private let apiProvider: APIUsageProviding
    @ObservationIgnored private let discovery: AccountDiscoveryProviding
    @ObservationIgnored private let accountRepo: AccountRepository
    @ObservationIgnored private let historyRepo: UsageHistoryRepository
    @ObservationIgnored private let eventRepo: EventRepository
    @ObservationIgnored private let settingsRepo: SettingsRepository
    @ObservationIgnored public let keychain: KeychainStore
    @ObservationIgnored private let alertEngine = AlertEngine()
    @ObservationIgnored private var firedKeys = Set<String>()
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var tickTask: Task<Void, Never>?
    @ObservationIgnored private var sessionTask: Task<Void, Never>?
    @ObservationIgnored private var agentTracker = AgentActivityTracker()
    @ObservationIgnored private let transcripts = SessionTranscriptReader()
    /// Finds Codex / Gemini CLI / Cursor agents by process (nil in demo/tests).
    @ObservationIgnored private let agentScanner: AgentProcessScanner?
    @ObservationIgnored private let otherAgents = OtherAgentsEnricher()

    public init(database: Database, keychain: KeychainStore = .init(),
                subscriptionProvider: SubscriptionUsageProviding = RoutingSubscriptionProvider(),
                apiProvider: APIUsageProviding? = nil,
                discovery: AccountDiscoveryProviding = ClaudeAccountDiscoveryProvider(),
                agentScanner: AgentProcessScanner? = AgentProcessScanner()) {
        self.agentScanner = agentScanner
        self.keychain = keychain
        self.subscriptionProvider = subscriptionProvider
        self.apiProvider = apiProvider ?? ClaudeAPIProvider(keychain: keychain)
        self.discovery = discovery
        self.accountRepo = AccountRepository(db: database)
        self.historyRepo = UsageHistoryRepository(db: database)
        self.eventRepo = EventRepository(db: database)
        self.settingsRepo = SettingsRepository(db: database)
    }

    public var history: UsageHistoryRepository { historyRepo }

    // MARK: Lifecycle

    public func start() async {
        settings = await settingsRepo.load()
        accounts = (try? await accountRepo.all()) ?? []
        LegacyMigration.migrateKeychain(accounts: accounts, into: keychain)
        firedKeys = (try? await eventRepo.firedKeys(since: Date().addingTimeInterval(-8 * 86400))) ?? []
        recentAlerts = (try? await eventRepo.recent(limit: 30)) ?? []
        for a in accounts {
            var st = AccountState()
            st.usage = try? await historyRepo.latest(accountId: a.id)   // last known values, shown with their timestamp
            st.status = a.isMonitored ? .unknown : .disabled
            states[a.id] = st
        }
        await rediscover(autoImport: accounts.isEmpty)
        try? await historyRepo.prune(olderThan: 60)
        startLoops()
        Log.app.info("AppModel started with \(self.accounts.count, privacy: .public) account(s)")
    }

    public func stop() {
        pollTask?.cancel(); tickTask?.cancel(); sessionTask?.cancel()
    }

    private func startLoops() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refreshAll()
                let interval = max(60, self?.settings.pollInterval ?? 180)
                try? await Task.sleep(for: .seconds(interval))
            }
        }
        // Agents change state quickly: scan sessions every 3 s (a few tiny JSON files).
        sessionTask?.cancel()
        sessionTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refreshSessions()
                try? await Task.sleep(for: .seconds(3))
            }
        }
        tickTask?.cancel()
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                await self?.tick()
            }
        }
    }

    /// Fast loop: refreshes sessions, re-evaluates time-based alerts (30/5 min before reset)
    /// and confirms resets as soon as a known reset time passes.
    private func tick() async {
        now = Date()
        for account in accounts where account.isMonitored {
            guard let st = states[account.id] else { continue }
            evaluateAlerts(account: account, previous: st.usage, current: st.usage, previousStatus: st.status, status: st.status)
            if let usage = st.usage, usage.windows.contains(where: { ($0.resetsAt ?? .distantFuture) <= now }),
               now.timeIntervalSince(st.lastAttempt ?? .distantPast) > 60 {
                await refresh(account)
            }
        }
        onStateChanged?()
    }

    /// Scans sessions, enriches them with titles and turns state changes into agent alerts.
    public func refreshSessions() async {
        var scanned = await discovery.scanSessions(configDirs: configDirs)
        for i in scanned.indices where scanned[i].isAlive {
            if let info = await transcripts.info(for: scanned[i]) {
                scanned[i].title = info.title
                scanned[i].lastPrompt = info.lastPrompt
            }
        }
        if let agentScanner { scanned += await otherAgents.enrich(await agentScanner.scan()) }
        sessions = scanned
        assignSessionAccounts()
        now = Date()
        agentTracker.reminderMinutes = settings.agentReminderMinutes
        for event in agentTracker.update(sessions: sessions, now: now) { emitAgentAlert(event) }
        onStateChanged?()
    }

    private func emitAgentAlert(_ event: AgentEvent) {
        let alert: IslandAlert
        let anon = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!
        switch event {
        case let .becameIdle(key, title, project, worked, accountId):
            let w = worked.map { L(" after %@ of work", Countdown.format($0)) } ?? ""
            alert = IslandAlert(accountId: accountId ?? anon, accountName: project, kind: .agentIdle, windowKey: "agent",
                                title: L("Agent finished"), message: L("%@ — done%@. Waiting for you.", title, w),
                                createdAt: Date(), dedupKey: "agent|\(key)|idle|\(Int(Date().timeIntervalSince1970))",
                                subject: title, minutes: worked.map { Int($0 / 60) })
        case let .stillWaiting(key, title, project, minutes, accountId):
            alert = IslandAlert(accountId: accountId ?? anon, accountName: project, kind: .agentWaiting, windowKey: "agent",
                                title: L("Waiting for %@ min", "\(minutes)"), message: L("%@ is sitting idle waiting for you.", title),
                                createdAt: Date(), dedupKey: "agent|\(key)|wait\(minutes)|\(Int(Date().timeIntervalSince1970))",
                                subject: title, minutes: minutes)
        }
        guard !settings.disabledAlerts.contains(alert.kind) else { return }
        recentAlerts.insert(alert, at: 0)
        if recentAlerts.count > 30 { recentAlerts.removeLast() }
        Task { try? await eventRepo.save(alert) }
        onAlert?(alert)
    }

    /// Agents for the island list: working first, then waiting (most recent first).
    public var agents: [ClaudeSession] {
        activeSessions.sorted {
            if $0.isWorking != $1.isWorking { return $0.isWorking }
            return ($0.statusSince ?? .distantPast) > ($1.statusSince ?? .distantPast)
        }
    }

    public var waitingAgents: Int { activeSessions.filter(\.isWaiting).count }

    private var configDirs: [String] {
        Array(Set(accounts.compactMap(\.configDir) + discovered.map(\.configDir)))
    }

    private func assignSessionAccounts() {
        for i in sessions.indices {
            sessions[i].accountId = accounts.first { $0.configDir == sessions[i].configDir }?.id
        }
    }

    // MARK: Discovery

    public func rediscover(autoImport: Bool = false) async {
        discovered = await discovery.discoverConfigs(extraDirs: settings.extraConfigDirs)
        discoveredTokenFiles = await discovery.discoverTokenFiles()
        await importCodexIfNeeded()
        await importCursorIfNeeded()
        if autoImport {
            for config in discovered where config.hasCredential { await importDiscovered(config) }
            for file in discoveredTokenFiles { await importTokenFile(file) }
        }
        sessions = await discovery.scanSessions(configDirs: configDirs)
        assignSessionAccounts()
    }

    public func isImported(_ config: DiscoveredConfig) -> Bool {
        accounts.contains { $0.configDir == config.configDir || ($0.accountUUID != nil && $0.accountUUID == config.accountUUID && $0.configDir == config.configDir) }
    }

    public func importDiscovered(_ config: DiscoveredConfig) async {
        guard !isImported(config) else { return }
        let base = config.displayName ?? config.email?.components(separatedBy: "@").first ?? "Claude Code"
        let name = config.configDir.hasSuffix("/.claude") ? base : "\(base) (\(URL(fileURLWithPath: config.configDir).lastPathComponent))"
        let account = Account(name: name, email: config.email, kind: config.kind, auth: .claudeCodeOAuth,
                              configDir: config.configDir, keychainService: config.keychainService,
                              accountUUID: config.accountUUID, organizationName: config.organizationName,
                              isPrimary: accounts.isEmpty)
        await add(account)
    }

    /// Adds a Codex account once when Codex CLI is installed (usage comes from its local files).
    /// Not re-added if the user removes it.
    private func importCodexIfNeeded() async {
        guard agentScanner != nil, !settings.autoImportedTools.contains(.codex), CodexLocal.isInstalled() else { return }
        settings.autoImportedTools.insert(.codex)
        guard !accounts.contains(where: { $0.aiTool == .codex }) else { return }
        await add(Account(name: "Codex", kind: .chatgpt, auth: .localFiles, configDir: CodexLocal.home().path,
                          isPrimary: false, tool: .codex))
    }

    /// Cursor / Grok CLI: added once when installed, so its agents have an account. No limits.
    private func importCursorIfNeeded() async {
        guard agentScanner != nil, !settings.autoImportedTools.contains(.cursor), CursorLocal.isInstalled() else { return }
        settings.autoImportedTools.insert(.cursor)
        guard !accounts.contains(where: { $0.aiTool == .cursor }) else { return }
        await add(Account(name: "Cursor", kind: .cursor, auth: .localFiles, configDir: CursorLocal.home().path,
                          isPrimary: false, tool: .cursor))
    }

    public func isImported(_ file: DiscoveredTokenFile) -> Bool {
        accounts.contains { $0.tokenFile == file.path }
    }

    /// Registers a `~/.config/claude/<name>.token` account. Only the path is stored.
    public func importTokenFile(_ file: DiscoveredTokenFile) async {
        guard !isImported(file) else { return }
        await add(Account(name: file.name, kind: .unknown, auth: .tokenFile, tokenFile: file.path))
    }

    // MARK: Account management

    public func add(_ account: Account, apiKey: String? = nil) async {
        var account = account
        if accounts.isEmpty { account.isPrimary = true }
        if let apiKey, !apiKey.isEmpty {
            do { try keychain.set(apiKey, for: ClaudeAPIProvider.keychainKey(for: account)) }
            catch { Log.app.error("Keychain write failed") }
        }
        accounts.append(account)
        states[account.id] = AccountState()
        try? await accountRepo.save(account)
        await refresh(account)
    }

    public func update(_ account: Account, apiKey: String? = nil) async {
        guard let idx = accounts.firstIndex(where: { $0.id == account.id }) else { return }
        accounts[idx] = account
        if let apiKey, !apiKey.isEmpty { try? keychain.set(apiKey, for: ClaudeAPIProvider.keychainKey(for: account)) }
        if !account.isMonitored { states[account.id]?.status = .disabled }
        try? await accountRepo.save(account)
        if account.isMonitored { await refresh(account) }
    }

    public func remove(_ account: Account) async {
        accounts.removeAll { $0.id == account.id }
        states[account.id] = nil
        try? keychain.delete(ClaudeAPIProvider.keychainKey(for: account))
        try? await accountRepo.delete(account.id)
        if !accounts.contains(where: \.isPrimary), let first = accounts.first { await setPrimary(first) }
    }

    public func setPrimary(_ account: Account) async {
        for i in accounts.indices {
            let should = accounts[i].id == account.id
            if accounts[i].isPrimary != should {
                accounts[i].isPrimary = should
                try? await accountRepo.save(accounts[i])
            }
        }
        onStateChanged?()
    }

    public func setMonitored(_ account: Account, _ on: Bool) async {
        var a = account
        a.isMonitored = on
        await update(a)
    }

    public var primaryAccount: Account? {
        accounts.first { $0.isPrimary && $0.isMonitored } ?? accounts.first { $0.isMonitored }
    }

    public func state(for account: Account) -> AccountState { states[account.id] ?? AccountState() }

    // MARK: Refresh

    public func refreshAll() async {
        isRefreshing = true
        defer { isRefreshing = false }
        now = Date()
        for account in accounts where account.isMonitored { await refresh(account) }
        sessions = await discovery.scanSessions(configDirs: configDirs)
        assignSessionAccounts()
        onStateChanged?()
    }

    public func refresh(_ account: Account, force: Bool = false) async {
        guard account.isMonitored else { states[account.id]?.status = .disabled; return }
        var st = states[account.id] ?? AccountState()
        let now = Date()
        if !force && now < st.nextAllowedFetch { return }
        let previous = st.usage
        let previousStatus = st.status
        st.lastAttempt = now
        st.status = .refreshing
        states[account.id] = st

        do {
            switch account.auth {
            case .claudeCodeOAuth, .tokenFile, .localFiles:
                let usage = try await subscriptionProvider.fetchUsage(for: account)
                st.usage = usage
                try? await historyRepo.record(usage, for: account.id)
                await recordResets(account: account, previous: previous, current: usage)
            case .adminAPIKey:
                let api = try await apiProvider.fetchUsage(for: account, days: 7)
                st.apiUsage = api
                try? await historyRepo.saveAPIUsage(api, for: account.id)
            case .none:
                throw ProviderError.noCredential
            }
            st.status = .connected
            st.lastError = nil
            st.nextAllowedFetch = .distantPast
        } catch let error as ProviderError {
            st.status = error.connectionStatus
            st.lastError = error.localizedDescription
            if case .rateLimited(let retry) = error { st.nextAllowedFetch = now.addingTimeInterval(retry ?? 300) }
            Log.usage.error("Refresh failed for account: \(String(describing: error), privacy: .public)")
        } catch {
            st.status = .unavailable
            st.lastError = Log.redact(error.localizedDescription)
        }
        states[account.id] = st
        evaluateAlerts(account: account, previous: previous, current: st.usage,
                       previousStatus: previousStatus == .refreshing ? .unknown : previousStatus, status: st.status)
        onStateChanged?()
    }

    private func recordResets(account: Account, previous: SubscriptionUsage?, current: SubscriptionUsage) async {
        guard let previous else { return }
        for w in current.windows {
            guard let prev = previous.window(w.kind), let prevReset = prev.resetsAt,
                  let newReset = w.resetsAt, newReset > prevReset, prevReset <= current.fetchedAt else { continue }
            try? await historyRepo.recordReset(accountId: account.id, window: w.kind, resetAt: prevReset, peak: prev.utilization)
        }
    }

    private func evaluateAlerts(account: Account, previous: SubscriptionUsage?, current: SubscriptionUsage?,
                                previousStatus: ConnectionStatus, status: ConnectionStatus) {
        let input = AlertEngine.Input(account: account, previous: previous, current: current,
                                      previousStatus: previousStatus, status: status, now: Date(),
                                      thresholds: settings.thresholds)
        let result = alertEngine.evaluate(input, alreadyFired: firedKeys, disabled: settings.disabledAlerts)
        firedKeys.formUnion(result.firedKeys)
        for alert in result.alerts {
            recentAlerts.insert(alert, at: 0)
            if recentAlerts.count > 30 { recentAlerts.removeLast() }
            Task { try? await eventRepo.save(alert) }
            onAlert?(alert)
        }
    }

    // MARK: Derived values for the UI

    /// The AI the user is using right now: a fixed mascot choice, else the agent that most recently
    /// changed state (started working or finished), else the primary account's tool.
    public var activeTool: AITool {
        if let fixed = settings.mascot.character?.fixedTool { return fixed }
        let alive = activeSessions
        let recent = { (s: [ClaudeSession]) in s.max { ($0.statusSince ?? .distantPast) < ($1.statusSince ?? .distantPast) } }
        if let working = recent(alive.filter(\.isWorking)) { return working.tool }
        if let last = recent(alive) { return last.tool }
        return primaryAccount?.aiTool ?? .claude
    }

    /// Account whose usage the island shows: the active tool's account when it has data, else the primary.
    public var displayAccount: Account? {
        let tool = activeTool
        if let a = accounts.first(where: { $0.isMonitored && $0.aiTool == tool && states[$0.id]?.usage != nil }) { return a }
        return primaryAccount
    }

    public var displayLevel: UsageLevel {
        guard let a = displayAccount else { return .unavailable }
        return settings.thresholds.worstLevel(states[a.id]?.usage)
    }

    public var primaryLevel: UsageLevel {
        guard let p = primaryAccount else { return .unavailable }
        return settings.thresholds.worstLevel(states[p.id]?.usage)
    }

    public var activeSessions: [ClaudeSession] { sessions.filter(\.isAlive) }
    public var busySessions: Int { activeSessions.filter(\.isWorking).count }

    public var connectedCount: Int { accounts.filter { states[$0.id]?.status == .connected }.count }

    /// Upcoming resets across monitored accounts, soonest first.
    public var upcomingResets: [(account: Account, window: UsageWindow)] {
        accounts.filter(\.isMonitored).flatMap { a in
            (states[a.id]?.usage?.windows ?? []).filter { ($0.resetsAt ?? .distantPast) > now }.map { (a, $0) }
        }.sorted { ($0.window.resetsAt ?? .distantFuture) < ($1.window.resetsAt ?? .distantFuture) }
    }

    /// Clears in-memory dedup keys (used by "Test alerts" in settings).
    public func emitTestAlert(_ kind: AlertKind) {
        guard let a = primaryAccount ?? accounts.first else { return }
        let s = states[a.id]?.usage?.session
        let alert = IslandAlert(accountId: a.id, accountName: a.name, kind: kind, windowKey: "session",
                                title: Demo.isEnabled ? (kind == .agentIdle ? L("Agent finished") : kind.displayName) : L("Test: %@", kind.displayName), message: L("Test alert triggered manually."),
                                createdAt: Date(), dedupKey: "test|\(UUID().uuidString)",
                                percentUsed: s.map { Int($0.utilization * 100) } ?? 50,
                                minutesToReset: s?.resetsAt.map { Int($0.timeIntervalSinceNow / 60) } ?? 30,
                                subject: agents.first?.displayTitle ?? L("Test agent"), minutes: 5)
        onAlert?(alert)
    }
}
