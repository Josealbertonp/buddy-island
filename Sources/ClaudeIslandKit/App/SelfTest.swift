import Foundation

/// `ClaudeIsland --self-test`: runs discovery and one real usage fetch per discovered account,
/// printing results without any secret. Used to verify integrations on a real Mac.
public enum SelfTest {
    public static func run() async -> Int32 {
        print("Claude Island self-test")
        let discovery = ClaudeAccountDiscoveryProvider()
        let configs = await discovery.discoverConfigs(extraDirs: [])
        print("• Configs do Claude Code: \(configs.count)")
        for c in configs {
            print("  - \(c.configDir.replacingOccurrences(of: NSHomeDirectory(), with: "~")) kind=\(c.kind.rawValue) keychain=\(c.hasKeychainItem) credFile=\(c.hasCredentialsFile) login=\(c.email != nil ? "sim" : "não")")
        }
        let tokenFiles = await discovery.discoverTokenFiles()
        print("• Arquivos .token: \(tokenFiles.map(\.name))")
        let sessions = await discovery.scanSessions(configDirs: configs.map(\.configDir))
        for sess in sessions where sess.isAlive {
            // Not MainActor: self-test blocks the main thread while it runs.
            let host = ProcessInspector.hostApp(of: sess.pid)?.localizedName ?? "?"
            print("  - pid \(sess.pid) \(sess.status ?? "?") host=\(host) tty=\(ProcessInspector.ttyPath(of: sess.pid) ?? "?") name=\(ProcessInspector.name(of: sess.pid) ?? "?")")
        }
        print("• Sessões: \(sessions.count) (ativas: \(sessions.filter(\.isAlive).count), trabalhando: \(sessions.filter { $0.isAlive && $0.status == "busy" }.count))")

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
                    "\(w.kind.storageKey)=\(Int((w.utilization * 100).rounded()))% reset=\(w.resetsAt.map { ISO8601.string($0) } ?? "n/d")"
                }.joined(separator: "  ")
                print("• Uso [\(a.name.replacingOccurrences(of: NSHomeDirectory(), with: "~"))]: \(desc)")
                print("  nível: \(UsageThresholds.default.worstLevel(u).displayName)")
            } catch {
                failures += 1
                print("• Uso [\(a.name)]: indisponível — \((error as? LocalizedError)?.errorDescription ?? "\(error)")")
            }
        }
        return failures == 0 ? 0 : 1
    }
}
