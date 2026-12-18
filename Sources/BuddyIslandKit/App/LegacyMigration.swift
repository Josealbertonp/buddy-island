import AppKit
import Foundation

/// One-time move from the app's previous name ("Claude Island", bundle id dev.claudeisland.app):
/// data folder, database, Keychain items, Claude Code status line, and the old app itself.
/// Runs at launch; every step is idempotent and skipped when there's nothing to migrate.
enum LegacyMigration {
    static let oldBundleID = "dev.claudeisland.app"
    static let oldSupportName = "ClaudeIsland"
    static let oldKeychainService = "dev.claudeisland.secrets"

    /// Copies the old Application Support folder (accounts, history, settings, status-line data).
    static func migrateData() {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let old = base.appendingPathComponent(oldSupportName), new = base.appendingPathComponent("BuddyIsland")
        guard fm.fileExists(atPath: old.path), !fm.fileExists(atPath: new.appendingPathComponent("buddyisland.sqlite").path) else { return }
        try? fm.createDirectory(at: new, withIntermediateDirectories: true)
        for item in (try? fm.contentsOfDirectory(atPath: old.path)) ?? [] {
            let target = item.replacingOccurrences(of: "claudeisland", with: "buddyisland")
            let dst = new.appendingPathComponent(target)
            if !fm.fileExists(atPath: dst.path) { try? fm.copyItem(at: old.appendingPathComponent(item), to: dst) }
        }
        DiagLog.write("migrated data from \(oldSupportName)")
    }

    /// Copies Admin API keys saved under the old Keychain service.
    static func migrateKeychain(accounts: [Account], into store: KeychainStore) {
        let old = KeychainStore(service: oldKeychainService)
        for a in accounts where a.auth == .adminAPIKey {
            let key = ClaudeAPIProvider.keychainKey(for: a)
            if !store.has(key), let secret = try? old.get(key) { try? store.set(secret, for: key) }
        }
    }

    /// Quits the old app (two islands would overlap) and moves it from /Applications to the Trash.
    @MainActor
    static func retireOldApp() {
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: oldBundleID) { app.terminate() }
        let fm = FileManager.default
        for path in ["/Applications/Claude Island.app", fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications/Claude Island.app").path] {
            guard fm.fileExists(atPath: path), Bundle(path: path)?.bundleIdentifier == oldBundleID else { continue }
            Task.detached { try? FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil) }
            DiagLog.write("moved old app to Trash: \(path)")
        }
    }
}
