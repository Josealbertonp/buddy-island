import AppKit
import Foundation

/// Opens Claude Code in Terminal for a given account.
///
/// Writes a small `.command` script and opens it with Terminal. The script *reads* the token file at
/// run time (`$(<file)`), so the token never appears in Claude Island's memory, arguments or logs.
public enum ClaudeLauncher {
    public static func canLaunch(_ account: Account) -> Bool {
        switch account.auth {
        case .tokenFile: account.tokenFile != nil
        case .claudeCodeOAuth: true
        default: false
        }
    }

    static func script(for account: Account) -> String? {
        func q(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        var lines = ["#!/bin/zsh -l", "clear", "echo \"Claude Island → \(account.name.replacingOccurrences(of: "\"", with: ""))\""]
        switch account.auth {
        case .tokenFile:
            guard let file = account.tokenFile else { return nil }
            lines.append("CLAUDE_CODE_OAUTH_TOKEN=\"$(<\(q(file)))\" exec claude")
        case .claudeCodeOAuth:
            if let dir = account.configDir, !dir.hasSuffix("/.claude") {
                lines.append("CLAUDE_CONFIG_DIR=\(q(dir)) exec claude")
            } else {
                lines.append("exec claude")
            }
        default:
            return nil
        }
        return lines.joined(separator: "\n") + "\n"
    }

    @MainActor
    public static func launch(_ account: Account) throws {
        guard let body = script(for: account) else { return }
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ClaudeIsland/launch", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("claude-\(account.id.uuidString.prefix(8)).command")
        try body.write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
        NSWorkspace.shared.open(file)
    }
}
