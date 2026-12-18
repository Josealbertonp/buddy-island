import Foundation
import Testing
@testable import ClaudeIslandKit

@Suite("Provider parsing")
struct ParsingTests {
    @Test func oauthUsageParsing() throws {
        let json = """
        {"five_hour":{"utilization":42.0,"resets_at":"2026-12-18T15:00:00.123456+00:00"},
         "seven_day":{"utilization":7,"resets_at":"2026-12-24T22:00:00Z"},
         "seven_day_opus":{"utilization":0,"resets_at":null},
         "extra_usage":{"is_enabled":false}}
        """
        let u = try ClaudeSubscriptionProvider.parse(Data(json.utf8), fetchedAt: Date())
        #expect(u.session?.utilization == 0.42)
        #expect(u.weekly?.utilization == 0.07)
        #expect(u.window(.weeklyModel("opus"))?.resetsAt == nil)  // never invented
        #expect(u.windows.count == 3)                              // extra_usage ignored
        #expect(u.session?.resetsAt != nil)
        #expect(u.windows.first?.kind == .session)
    }

    @Test func oauthUsageRejectsGarbage() {
        #expect(throws: ProviderError.self) { try ClaudeSubscriptionProvider.parse(Data("[]".utf8), fetchedAt: Date()) }
        #expect(throws: ProviderError.self) { try ClaudeSubscriptionProvider.parse(Data("{}".utf8), fetchedAt: Date()) }
    }

    @Test func rateLimitHeaderParsing() throws {
        let h = [
            "Anthropic-Ratelimit-Unified-5h-Utilization": "0.42",
            "anthropic-ratelimit-unified-5h-reset": "1800000000",
            "anthropic-ratelimit-unified-7d-utilization": "0.9",
            "anthropic-ratelimit-unified-7d-reset": "1800500000",
        ]
        let u = try ClaudeRateLimitHeaderProvider.parse(headers: h, fetchedAt: Date())
        #expect(u.session?.utilization == 0.42)
        #expect(u.session?.resetsAt == Date(timeIntervalSince1970: 1_800_000_000))
        #expect(u.weekly?.utilization == 0.9)
        #expect(throws: ProviderError.self) { try ClaudeRateLimitHeaderProvider.parse(headers: [:], fetchedAt: Date()) }
    }

    @Test func analyticsMerge() {
        let usage: [[String: Any]] = [
            ["starting_at": "2026-09-03T00:00:00Z", "usage": ["uncached_input_tokens": 100, "output_tokens": 50,
              "cache_read_input_tokens": 10, "cache_creation": ["ephemeral_5m_input_tokens": 5, "ephemeral_1h_input_tokens": 1]]],
            ["starting_at": "2026-09-03T00:00:00Z", "usage": ["uncached_input_tokens": 1, "output_tokens": 1]],
            ["starting_at": "2026-09-04T00:00:00Z", "usage": ["uncached_input_tokens": 7, "output_tokens": 3]],
        ]
        let cost: [[String: Any]] = [
            ["starting_at": "2026-09-03T00:00:00Z", "cost": ["currency": "USD", "amount": "250.000000"]],
            ["starting_at": "2026-09-03T00:00:00Z", "cost": ["currency": "USD", "amount": "50.5"]],
        ]
        let api = ClaudeAPIProvider.merge(usage: usage, cost: cost, refreshedAt: nil, fetchedAt: Date())
        #expect(api.days.count == 2)
        #expect(api.days[0].inputTokens == 101)
        #expect(api.days[0].cacheWriteTokens == 6)
        #expect(api.days[0].costUSD == 3.005)   // cents → dollars
        #expect(api.days[1].costUSD == nil)
        #expect(api.totalOutput == 54)
    }

    @Test func credentialParsingNeverLeaksToken() {
        let json = #"{"claudeAiOauth":{"accessToken":"sk-ant-oat01-SECRET","expiresAt":4102444800000,"subscriptionType":"max"}}"#
        let c = ClaudeOAuthCredential.parse(Data(json.utf8))
        #expect(c?.subscriptionType == "max")
        #expect(c?.isExpired == false)
        #expect(!(c.map { "\($0)" } ?? "").contains("SECRET"))
        #expect(!(c.map { String(reflecting: $0) } ?? "").contains("SECRET"))
    }

    @Test func logRedaction() {
        let s = Log.redact(#"Authorization: Bearer abc.def-123 key sk-ant-api03-XYZ {"accessToken": "tok"}"#)
        #expect(!s.contains("abc.def"))
        #expect(!s.contains("XYZ"))
        #expect(!s.contains("\"tok\""))
    }

    @Test func accountKindInference() {
        #expect(AccountKind.infer(organizationType: "claude_team", seatTier: "team_standard", rateLimitTier: "default_raven", subscriptionType: nil) == .team)
        #expect(AccountKind.infer(organizationType: nil, seatTier: nil, rateLimitTier: "default_claude_max_20x", subscriptionType: nil) == .max)
        #expect(AccountKind.infer(organizationType: nil, seatTier: nil, rateLimitTier: nil, subscriptionType: "pro") == .pro)
        #expect(AccountKind.infer(organizationType: nil, seatTier: nil, rateLimitTier: nil, subscriptionType: nil) == .unknown)
    }

    @Test func keychainServiceNaming() {
        #expect(ClaudeCodeCredentialReader.keychainService(forConfigDir: "/x", isDefault: true) == "Claude Code-credentials")
        let custom = ClaudeCodeCredentialReader.keychainService(forConfigDir: "/Users/a/.claude-work", isDefault: false)
        #expect(custom.hasPrefix("Claude Code-credentials-"))
        #expect(custom.count == "Claude Code-credentials-".count + 8)
    }
}

@Suite("Persistence")
struct DatabaseTests {
    func makeDB() async throws -> Database {
        let db = try Database.inMemory()
        try await db.migrate()
        return db
    }

    @Test func accountsRoundTrip() async throws {
        let repo = AccountRepository(db: try await makeDB())
        var a = Account(name: "Max", email: "a@b.c", kind: .max, auth: .tokenFile, tokenFile: "/tmp/x.token", isPrimary: true)
        try await repo.save(a)
        try await repo.save(Account(name: "API", kind: .api, auth: .adminAPIKey))
        a.name = "Max renomeada"
        try await repo.save(a)
        let all = try await repo.all()
        #expect(all.count == 2)
        #expect(all.first?.name == "Max renomeada")   // order preserved on update
        #expect(all.first?.tokenFile == "/tmp/x.token")
        try await repo.delete(a.id)
        #expect(try await repo.all().count == 1)
    }

    @Test func usageHistoryAndResets() async throws {
        let db = try await makeDB()
        let repo = UsageHistoryRepository(db: db)
        let id = UUID()
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        try await repo.record(SubscriptionUsage(fetchedAt: t, windows: [UsageWindow(kind: .session, utilization: 0.2, resetsAt: t.addingTimeInterval(100))]), for: id)
        try await repo.record(SubscriptionUsage(fetchedAt: t.addingTimeInterval(60), windows: [
            UsageWindow(kind: .session, utilization: 0.3, resetsAt: nil),
            UsageWindow(kind: .weeklyModel("opus"), utilization: 0.1, resetsAt: nil)]), for: id)
        let latest = try await repo.latest(accountId: id)
        #expect(latest?.windows.count == 2)
        #expect(latest?.session?.utilization == 0.3)
        #expect(latest?.window(.weeklyModel("opus")) != nil)
        #expect(try await repo.samples(accountId: id, since: t.addingTimeInterval(-1)).count == 3)

        try await repo.recordReset(accountId: id, window: .session, resetAt: t, peak: 1.0)
        try await repo.recordReset(accountId: id, window: .session, resetAt: t, peak: 1.0) // ignored duplicate
        #expect(try await repo.resets(accountId: id).count == 1)
    }

    @Test func eventsAndDedupKeysPersist() async throws {
        let repo = EventRepository(db: try await makeDB())
        let a = IslandAlert(accountId: UUID(), accountName: "x", kind: .usage80, windowKey: "session", title: "t",
                            message: "m", createdAt: Date(), dedupKey: "k1")
        try await repo.save(a)
        #expect(try await repo.firedKeys(since: Date().addingTimeInterval(-60)) == ["k1"])
        #expect(try await repo.recent().first?.kind == .usage80)
    }

    @Test func settingsRoundTripAndTolerantDecoding() async throws {
        let db = try await makeDB()
        let repo = SettingsRepository(db: db)
        var s = AppSettings()
        s.thresholds.redBelow = 0.15
        s.mascot.personality = .sarcastico
        s.disabledAlerts = [.reset30min]
        try await repo.save(s)
        #expect(await repo.load() == s)
        // Unknown/missing keys must not break loading.
        try await db.execute("INSERT OR REPLACE INTO settings(key, json) VALUES('app', ?)", [.text(#"{"pollInterval":60,"futureKey":1}"#)])
        let loaded = await repo.load()
        #expect(loaded.pollInterval == 60)
        #expect(loaded.thresholds == .default)
    }

    @Test func migrationIsIdempotent() async throws {
        let db = try await makeDB()
        try await db.migrate()
        try await db.migrate()
        #expect(try await db.query("SELECT value FROM meta WHERE key='schema_version'").first?["value"]?.string == "1")
    }
}

@Suite("Notch geometry")
struct GeometryTests {
    @Test func notchedScreen() {
        // 14" MacBook Pro: 1512×982 points, notch ≈ 185 pt wide, 32 pt tall.
        let frame = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let g = NotchGeometry.compute(screenFrame: frame, visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 950), safeAreaTop: 32,
                                      auxLeft: CGRect(x: 0, y: 950, width: 663.5, height: 32),
                                      auxRight: CGRect(x: 848.5, y: 950, width: 663.5, height: 32))
        #expect(g.hasNotch)
        #expect(g.notchWidth == 185)
        #expect(g.centerX == 756)
        #expect(g.topHeight == 32)
        let compact = g.size(for: .compact)
        #expect(compact.width > g.notchWidth)                    // wings visible on both sides
        #expect(g.size(for: .expanded).height > compact.height)
        // Panel stays flush with the top edge and contains every presentation.
        #expect(g.panelFrame.maxY == frame.maxY)
        for m in [IslandMode.compact, .peek, .expanded] { #expect(g.panelFrame.contains(g.islandRect(for: m))) }
    }

    @Test func screenWithoutNotch() {
        let frame = CGRect(x: 1512, y: 0, width: 2560, height: 1440)  // external monitor to the right
        let g = NotchGeometry.compute(screenFrame: frame, visibleFrame: CGRect(x: 1512, y: 0, width: 2560, height: 1415),
                                      safeAreaTop: 0, auxLeft: nil, auxRight: nil)
        #expect(!g.hasNotch)
        #expect(g.centerX == frame.midX)
        #expect(g.topHeight == 25)
        #expect(g.islandRect(for: .compact).maxY == frame.maxY)
    }
}

@Suite("Discovery (read-only)")
struct DiscoveryTests {
    func makeHome() throws -> URL {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("ci-home-\(UUID().uuidString)")
        let fm = FileManager.default
        try fm.createDirectory(at: home.appendingPathComponent(".claude/sessions"), withIntermediateDirectories: true)
        try fm.createDirectory(at: home.appendingPathComponent(".claude-work/sessions"), withIntermediateDirectories: true)
        try fm.createDirectory(at: home.appendingPathComponent(".config/claude"), withIntermediateDirectories: true)
        try #"{"oauthAccount":{"emailAddress":"me@x.com","organizationType":"claude_max","accountUuid":"u1"}}"#
            .write(to: home.appendingPathComponent(".claude.json"), atomically: true, encoding: .utf8)
        try #"{"oauthAccount":{"emailAddress":"work@x.com","seatTier":"team_standard","accountUuid":"u2"}}"#
            .write(to: home.appendingPathComponent(".claude-work/.claude.json"), atomically: true, encoding: .utf8)
        let sess = #"{"pid":\#(ProcessInfo.processInfo.processIdentifier),"sessionId":"s","cwd":"/tmp/proj","status":"busy","updatedAt":1800000000000}"#
        try sess.write(to: home.appendingPathComponent(".claude/sessions/1.json"), atomically: true, encoding: .utf8)
        try #"{"pid":999999,"status":"idle"}"#.write(to: home.appendingPathComponent(".claude-work/sessions/2.json"), atomically: true, encoding: .utf8)
        try "tok".write(to: home.appendingPathComponent(".config/claude/personal.token"), atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: home.appendingPathComponent(".config/claude/personal.token").path)
        try "tok".write(to: home.appendingPathComponent(".config/claude/open.token"), atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: home.appendingPathComponent(".config/claude/open.token").path)
        return home
    }

    @Test func discoversConfigsSessionsAndTokenFiles() async throws {
        let home = try makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let workDir = home.appendingPathComponent(".claude-work").standardizedFileURL.path
        let workService = ClaudeCodeCredentialReader.keychainService(forConfigDir: workDir, isDefault: false)
        let p = ClaudeAccountDiscoveryProvider(home: home, environment: [:],
                                               keychainServices: { ["Claude Code-credentials", workService] })
        let configs = await p.discoverConfigs(extraDirs: [])
        #expect(configs.count == 2)
        let main = configs.first { $0.configDir.hasSuffix("/.claude") }
        #expect(main?.email == "me@x.com")
        #expect(main?.kind == .max)
        #expect(main?.hasKeychainItem == true)
        let work = configs.first { $0.configDir.hasSuffix("/.claude-work") }
        #expect(work?.kind == .team)
        #expect(work?.hasKeychainItem == true)

        let sessions = await p.scanSessions(configDirs: configs.map(\.configDir))
        #expect(sessions.count == 2)
        #expect(sessions.first?.isAlive == true)        // alive sessions sorted first
        #expect(sessions.first?.status == "busy")
        #expect(sessions.last?.isAlive == false)

        let tokens = await p.discoverTokenFiles()
        #expect(tokens.map(\.name) == ["open", "personal"])
        #expect(tokens.first { $0.name == "open" }?.permissionsOK == false)
        #expect(tokens.first { $0.name == "personal" }?.permissionsOK == true)
    }

    @Test func discoveryDoesNotModifyFiles() async throws {
        let home = try makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let profile = home.appendingPathComponent(".claude.json")
        let before = try Data(contentsOf: profile)
        let mtime = try FileManager.default.attributesOfItem(atPath: profile.path)[.modificationDate] as? Date
        let p = ClaudeAccountDiscoveryProvider(home: home, environment: [:], keychainServices: { [] })
        _ = await p.discoverConfigs(extraDirs: [])
        _ = await p.scanSessions(configDirs: [home.appendingPathComponent(".claude").path])
        #expect(try Data(contentsOf: profile) == before)
        #expect(try FileManager.default.attributesOfItem(atPath: profile.path)[.modificationDate] as? Date == mtime)
    }

    @Test func launcherScriptNeverEmbedsToken() {
        let a = Account(name: "x", auth: .tokenFile, tokenFile: "/Users/a/.config/claude/x.token")
        let s = ClaudeLauncher.script(for: a) ?? ""
        #expect(s.contains("CLAUDE_CODE_OAUTH_TOKEN=\"$(<'/Users/a/.config/claude/x.token')\""))
        let custom = Account(name: "w", auth: .claudeCodeOAuth, configDir: "/Users/a/.claude-work")
        #expect(ClaudeLauncher.script(for: custom)?.contains("CLAUDE_CONFIG_DIR='/Users/a/.claude-work'") == true)
    }
}

/// Fake providers to exercise AppModel end-to-end without network.
struct FakeSubscriptionProvider: SubscriptionUsageProviding {
    let result: Result<SubscriptionUsage, ProviderError>
    func fetchUsage(for account: Account) async throws -> SubscriptionUsage { try result.get() }
}

struct FakeDiscovery: AccountDiscoveryProviding {
    func discoverConfigs(extraDirs: [String]) async -> [DiscoveredConfig] { [] }
    func scanSessions(configDirs: [String]) async -> [ClaudeSession] { [] }
    func discoverTokenFiles() async -> [DiscoveredTokenFile] { [] }
}

@Suite("AppModel integration")
@MainActor
struct AppModelTests {
    @Test func refreshStoresUsageAndEmitsAlerts() async throws {
        let db = try Database.inMemory()
        try await db.migrate()
        let usage = SubscriptionUsage(fetchedAt: Date(), windows: [
            UsageWindow(kind: .session, utilization: 0.92, resetsAt: Date().addingTimeInterval(3 * 3600))])
        let model = AppModel(database: db, keychain: KeychainStore(service: "dev.claudeisland.tests"),
                             subscriptionProvider: FakeSubscriptionProvider(result: .success(usage)), discovery: FakeDiscovery())
        var alerts: [IslandAlert] = []
        model.onAlert = { alerts.append($0) }
        let account = Account(name: "Teste", kind: .pro, auth: .claudeCodeOAuth)
        await model.add(account)
        #expect(model.state(for: account).status == .connected)
        #expect(model.state(for: account).usage?.session?.utilization == 0.92)
        #expect(model.primaryAccount?.id == account.id)
        #expect(model.primaryLevel == .red)
        #expect(alerts.map(\.kind) == [.usage90])
        // Second refresh: same cycle, no duplicate alert.
        await model.refresh(account, force: true)
        #expect(alerts.count == 1)
        #expect(try await model.history.samples(accountId: account.id, since: .distantPast).count == 2)
    }

    @Test func failuresAreUnavailableNotSimulated() async throws {
        let db = try Database.inMemory()
        try await db.migrate()
        let model = AppModel(database: db, keychain: KeychainStore(service: "dev.claudeisland.tests"),
                             subscriptionProvider: FakeSubscriptionProvider(result: .failure(.unauthorized)), discovery: FakeDiscovery())
        var alerts: [IslandAlert] = []
        model.onAlert = { alerts.append($0) }
        let account = Account(name: "Teste", auth: .claudeCodeOAuth)
        await model.add(account)
        #expect(model.state(for: account).status == .authFailed)
        #expect(model.state(for: account).usage == nil)
        #expect(model.primaryLevel == .unavailable)
        #expect(alerts.map(\.kind) == [.authFailed])
    }
}
