import Foundation

/// Cursor's agent CLI (`cursor-agent`, now shipped together with the Grok CLI as `grok`).
/// Only used to tell whether it's installed: its login is never read, and it keeps no usage
/// limits on disk, so a Cursor account shows its agents but no limit bars.
public enum CursorLocal {
    public static func isInstalled(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> Bool {
        let fm = FileManager.default
        return [".grok/auth.json", ".local/bin/cursor-agent", ".local/bin/grok", ".cursor/cli-config.json"]
            .contains { fm.fileExists(atPath: home.appendingPathComponent($0).path) }
    }

    /// Where the CLI keeps its data (shown in Accounts).
    public static func home(userHome: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        let grok = userHome.appendingPathComponent(".grok")
        return FileManager.default.fileExists(atPath: grok.path) ? grok : userHome.appendingPathComponent(".cursor")
    }
}
