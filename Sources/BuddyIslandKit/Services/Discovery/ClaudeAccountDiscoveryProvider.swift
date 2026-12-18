import Darwin
import Foundation

/// Finds Claude Code configurations and live sessions on this Mac. Strictly read-only:
/// it never writes, moves or rewrites any Claude Code file, and never reads secret values
/// (Keychain items are enumerated by attributes only).
public struct ClaudeAccountDiscoveryProvider: AccountDiscoveryProviding {
    private let home: URL
    private let environment: [String: String]
    private let keychainServices: @Sendable () -> [String]

    public init(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        keychainServices: @escaping @Sendable () -> [String] = {
            KeychainStore.genericPasswordServices(withPrefix: ClaudeCodeCredentialReader.baseService)
        }
    ) {
        self.home = home
        self.environment = environment
        self.keychainServices = keychainServices
    }

    public var defaultConfigDir: String { home.appendingPathComponent(".claude").path }

    /// Candidate config dirs: default, $CLAUDE_CONFIG_DIR, ~/.claude-* siblings and user-provided dirs.
    func candidateDirs(extraDirs: [String]) -> [String] {
        var dirs: [String] = [defaultConfigDir]
        if let env = environment["CLAUDE_CONFIG_DIR"], !env.isEmpty { dirs.append(expand(env)) }
        let fm = FileManager.default
        if let entries = try? fm.contentsOfDirectory(atPath: home.path) {
            for e in entries where e.hasPrefix(".claude-") || e.hasPrefix(".claude_") {
                let p = home.appendingPathComponent(e).path
                var isDir: ObjCBool = false
                if fm.fileExists(atPath: p, isDirectory: &isDir), isDir.boolValue { dirs.append(p) }
            }
        }
        let xdg = home.appendingPathComponent(".config/claude").path
        if fm.fileExists(atPath: xdg) { dirs.append(xdg) }
        dirs += extraDirs.map(expand)
        var seen = Set<String>()
        return dirs.map { URL(fileURLWithPath: $0).standardizedFileURL.path }.filter { seen.insert($0).inserted }
    }

    private func expand(_ path: String) -> String {
        path.hasPrefix("~") ? home.path + path.dropFirst() : path
    }

    public func discoverConfigs(extraDirs: [String]) async -> [DiscoveredConfig] {
        let services = Set(keychainServices())
        let fm = FileManager.default
        var results: [DiscoveredConfig] = []
        for dir in candidateDirs(extraDirs: extraDirs) {
            let isDefault = dir == defaultConfigDir
            // Default install keeps its profile at ~/.claude.json; custom dirs keep it inside the dir.
            let profile = isDefault ? home.appendingPathComponent(".claude.json").path
                                    : URL(fileURLWithPath: dir).appendingPathComponent(".claude.json").path
            let credFile = URL(fileURLWithPath: dir).appendingPathComponent(".credentials.json").path
            let service = ClaudeCodeCredentialReader.keychainService(forConfigDir: dir, isDefault: isDefault)
            guard fm.fileExists(atPath: dir) || fm.fileExists(atPath: profile) else { continue }

            let oauth = Self.readOAuthAccount(profilePath: profile)
            let hasItem = services.contains(service)
            let hasFile = fm.fileExists(atPath: credFile)
            // Skip dirs with no identity and no credential (e.g. empty leftovers).
            guard oauth != nil || hasItem || hasFile else { continue }

            results.append(DiscoveredConfig(
                configDir: dir, profilePath: profile, keychainService: service,
                hasKeychainItem: hasItem, hasCredentialsFile: hasFile,
                email: oauth?["emailAddress"] as? String,
                displayName: (oauth?["displayName"] as? String) ?? (oauth?["fullName"] as? String),
                organizationName: oauth?["organizationName"] as? String,
                accountUUID: oauth?["accountUuid"] as? String,
                kind: AccountKind.infer(
                    organizationType: oauth?["organizationType"] as? String,
                    seatTier: oauth?["seatTier"] as? String,
                    rateLimitTier: (oauth?["userRateLimitTier"] as? String) ?? (oauth?["organizationRateLimitTier"] as? String),
                    subscriptionType: nil)
            ))
        }
        Log.discovery.info("Discovered \(results.count, privacy: .public) Claude Code config(s)")
        return results
    }

    static func readOAuthAccount(profilePath: String) -> [String: Any]? {
        guard let data = FileManager.default.contents(atPath: profilePath),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return root["oauthAccount"] as? [String: Any]
    }

    public func scanSessions(configDirs: [String]) async -> [ClaudeSession] {
        var sessions: [ClaudeSession] = []
        let fm = FileManager.default
        for dir in configDirs {
            let sdir = URL(fileURLWithPath: dir).appendingPathComponent("sessions")
            guard let files = try? fm.contentsOfDirectory(at: sdir, includingPropertiesForKeys: nil) else { continue }
            for file in files where file.pathExtension == "json" {
                guard let data = try? Data(contentsOf: file),
                      let s = Self.parseSession(data, configDir: dir) else { continue }
                sessions.append(s)
            }
        }
        return sessions.sorted { ($0.isAlive ? 0 : 1, -($0.updatedAt ?? .distantPast).timeIntervalSince1970) < ($1.isAlive ? 0 : 1, -($1.updatedAt ?? .distantPast).timeIntervalSince1970) }
    }

    static func parseSession(_ data: Data, configDir: String, isAlive: (Int32) -> Bool = Self.processIsAlive) -> ClaudeSession? {
        guard let d = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let pid = (d["pid"] as? NSNumber)?.int32Value else { return nil }
        func ms(_ k: String) -> Date? { (d[k] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1000) } }
        return ClaudeSession(
            pid: pid, sessionId: d["sessionId"] as? String, name: d["name"] as? String, cwd: d["cwd"] as? String,
            status: d["status"] as? String, kind: d["kind"] as? String, entrypoint: d["entrypoint"] as? String,
            version: d["version"] as? String, startedAt: ms("startedAt"), updatedAt: ms("updatedAt"),
            statusSince: ms("statusUpdatedAt") ?? ms("updatedAt"),
            configDir: configDir, isAlive: isAlive(pid)
        )
    }

    /// Token files used by the `claude-<account>` shell workflow (`~/.config/claude/*.token`).
    public func discoverTokenFiles() async -> [DiscoveredTokenFile] {
        let dir = home.appendingPathComponent(".config/claude")
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(atPath: dir.path) else { return [] }
        return files.filter { $0.hasSuffix(".token") }.sorted().map { file in
            let path = dir.appendingPathComponent(file).path
            let perms = (try? fm.attributesOfItem(atPath: path)[.posixPermissions] as? NSNumber)?.intValue ?? 0
            return DiscoveredTokenFile(name: String(file.dropLast(6)), path: path, permissionsOK: perms & 0o077 == 0)
        }
    }

    /// `kill(pid, 0)` checks existence without sending a signal.
    public static func processIsAlive(_ pid: Int32) -> Bool {
        guard pid > 0 else { return false }
        return kill(pid, 0) == 0 || errno == EPERM
    }
}
