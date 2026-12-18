import Foundation

/// `ClaudeIsland --self-test`: runs discovery and one real usage fetch per discovered account,
/// printing results without any secret. Used to verify integrations on a real Mac.
public enum SelfTest {
    public static func run() async -> Int32 {
        print("Claude Island self-test")
        let discovery = ClaudeAccountDiscoveryProvider()
        let configs = await discovery.discoverConfigs(extraDirs: [])
        print("• Claude Code configs: \(configs.count)")
        for c in configs {
            print("  - \(c.configDir.replacingOccurrences(of: NSHomeDirectory(), with: "~")) kind=\(c.kind.rawValue) keychain=\(c.hasKeychainItem) credFile=\(c.hasCredentialsFile) login=\(c.email != nil ? "yes" : "no")")
        }
        let tokenFiles = await discovery.discoverTokenFiles()
        print("• .token files: \(tokenFiles.map(\.name))")
        let sessions = await discovery.scanSessions(configDirs: configs.map(\.configDir))
        for sess in sessions where sess.isAlive {
            // Not MainActor: self-test blocks the main thread while it runs.
            let host = ProcessInspector.hostApp(of: sess.pid)?.localizedName ?? "?"
            print("  - pid \(sess.pid) \(sess.status ?? "?") host=\(host) tty=\(ProcessInspector.ttyPath(of: sess.pid) ?? "?") name=\(ProcessInspector.name(of: sess.pid) ?? "?")")
        }
        print("• Sessions: \(sessions.count) (alive: \(sessions.filter(\.isAlive).count), working: \(sessions.filter { $0.isAlive && $0.status == "busy" }.count))")

        let scanner = AgentProcessScanner()
        _ = await scanner.scan()
        try? await Task.sleep(for: .seconds(2))
        let procs = await scanner.scan()
        print("• Other AI agents (processes): \(procs.count)")
        for p in procs {
            print("  - \(p.tool.displayName) pid \(p.pid) \(p.status ?? "?") cwd=\(p.cwd?.replacingOccurrences(of: NSHomeDirectory(), with: "~") ?? "?") exe=\(p.entrypoint ?? "?")")
        }

        print("• Claude usage via status line: \(ClaudeStatusLine.isInstalled() ? "connected" : "not connected")")
        let provider = RoutingSubscriptionProvider()
        var failures: Int32 = 0
        var accounts = configs.filter(\.hasCredential).map {
            Account(name: $0.configDir, kind: $0.kind, auth: .claudeCodeOAuth, configDir: $0.configDir, keychainService: $0.keychainService)
        }
        accounts += tokenFiles.map { Account(name: "token:\($0.name)", auth: .tokenFile, tokenFile: $0.path) }
        for a in accounts {
            do {
                let u = try await provider.fetchUsage(for: a)
                let desc = u.windows.map { w in
                    "\(w.kind.storageKey)=\(Int((w.utilization * 100).rounded()))% reset=\(w.resetsAt.map { ISO8601.string($0) } ?? "n/a")"
                }.joined(separator: "  ")
                print("• Usage [\(a.name.replacingOccurrences(of: NSHomeDirectory(), with: "~"))]: \(desc)")
                print("  level: \(UsageThresholds.default.worstLevel(u).displayName)")
            } catch {
                failures += 1
                print("• Usage [\(a.name)]: unavailable — \((error as? LocalizedError)?.errorDescription ?? "\(error)")")
            }
        }
        return failures == 0 ? 0 : 1
    }
}
