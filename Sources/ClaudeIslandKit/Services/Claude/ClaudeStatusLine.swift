import Foundation

/// Reads Claude subscription limits the **official** way: Claude Code pipes a JSON payload to the
/// user's status-line command, including `rate_limits.five_hour` / `seven_day`
/// (`used_percentage` 0–100, `resets_at` epoch seconds). Claude Island registers itself as that
/// command (`ClaudeIsland --statusline`), saves the numbers to a local file and prints a short line.
/// No OAuth token is ever read. Docs: https://code.claude.com/docs/en/statusline
public enum ClaudeStatusLine {
    public static var supportDir: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ClaudeIsland", isDirectory: true)
    }
    public static var snapshotURL: URL { supportDir.appendingPathComponent("claude-statusline.json") }
    public static var chainURL: URL { supportDir.appendingPathComponent("statusline-chain.txt") }
    public static let flag = "--statusline"

    // MARK: Status-line command (runs inside Claude Code, must be fast)

    /// Handles one status-line invocation: records limits, returns the text to print.
    public static func handle(stdin: Data, now: Date = Date(), snapshot: URL = snapshotURL, chain: URL = chainURL) -> String {
        let payload = (try? JSONSerialization.jsonObject(with: stdin) as? [String: Any]) ?? [:]
        var ours: String?
        if let limits = payload["rate_limits"] as? [String: Any] {
            let configDir = configDir(fromTranscript: payload["transcript_path"] as? String)
            record(limits: limits, configDir: configDir, now: now, file: snapshot)
            ours = summary(limits)
        }
        // Keep the user's previous status line, if they had one.
        let previous = runChained(command: (try? String(contentsOf: chain, encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines), stdin: stdin)
        return [previous, ours].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: "  ·  ")
    }

    /// `~/.claude/projects/<x>/<id>.jsonl` → `~/.claude` (identifies the account/config dir).
    static func configDir(fromTranscript path: String?) -> String {
        if let path, let r = path.range(of: "/projects/") { return String(path[..<r.lowerBound]) }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude").path
    }

    static func summary(_ limits: [String: Any]) -> String? {
        func pct(_ k: String) -> String? {
            ((limits[k] as? [String: Any])?["used_percentage"] as? NSNumber).map { "\($0.intValue)%" }
        }
        let parts = [pct("five_hour").map { "5h \($0)" }, pct("seven_day").map { "7d \($0)" }].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    static func record(limits: [String: Any], configDir: String, now: Date, file: URL) {
        var all = (try? JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any]) ?? [:]
        var entry: [String: Any] = ["updatedAt": now.timeIntervalSince1970]
        for key in ["five_hour", "seven_day"] {
            if let w = limits[key] as? [String: Any] { entry[key] = w }
        }
        all[configDir] = entry
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONSerialization.data(withJSONObject: all) { try? data.write(to: file, options: .atomic) }
    }

    static func runChained(command: String?, stdin: Data) -> String? {
        guard let command, !command.isEmpty else { return nil }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", command]
        let input = Pipe(), output = Pipe()
        p.standardInput = input; p.standardOutput = output; p.standardError = Pipe()
        guard (try? p.run()) != nil else { return nil }
        input.fileHandleForWriting.write(stdin)
        try? input.fileHandleForWriting.close()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self).split(separator: "\n").first.map(String.init)
    }

    // MARK: Reading (in the app)

    /// Last limits Claude Code reported for a config dir. `fetchedAt` = when Claude Code sent them.
    public static func usage(configDir: String, file: URL = snapshotURL) -> SubscriptionUsage? {
        guard let all = try? JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any],
              let entry = all[URL(fileURLWithPath: configDir).standardizedFileURL.path] as? [String: Any] ?? all[configDir] as? [String: Any],
              let updated = (entry["updatedAt"] as? NSNumber)?.doubleValue else { return nil }
        var windows: [UsageWindow] = []
        for (key, kind) in [("five_hour", UsageWindowKind.session), ("seven_day", .weekly)] {
            guard let w = entry[key] as? [String: Any], let pct = (w["used_percentage"] as? NSNumber)?.doubleValue else { continue }
            let reset = (w["resets_at"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
            windows.append(UsageWindow(kind: kind, utilization: pct / 100, resetsAt: reset))
        }
        return windows.isEmpty ? nil : SubscriptionUsage(fetchedAt: Date(timeIntervalSince1970: updated), windows: windows)
    }

    // MARK: Installing into Claude Code settings

    public static var settingsURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json")
    }

    /// Shell command Claude Code runs: this app's executable with `--statusline`.
    public static var command: String {
        let exe = Bundle.main.executableURL?.path ?? CommandLine.arguments[0]
        return "'\(exe.replacingOccurrences(of: "'", with: "'\\''"))' \(flag)"
    }

    public static func isInstalled(settings: URL = settingsURL) -> Bool {
        currentCommand(settings: settings)?.contains(flag) == true
    }

    static func currentCommand(settings: URL) -> String? {
        guard let data = try? Data(contentsOf: settings),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sl = root["statusLine"] as? [String: Any] else { return nil }
        return sl["command"] as? String
    }

    public enum InstallError: Error { case unreadableSettings }

    /// Adds Claude Island as the status line. Backs up settings.json first and chains an existing
    /// status line command so the user's own status line keeps working.
    public static func install(command: String = command, settings: URL = settingsURL, chain: URL = chainURL, now: Date = Date()) throws {
        let fm = FileManager.default
        var root: [String: Any] = [:]
        if fm.fileExists(atPath: settings.path) {
            guard let data = try? Data(contentsOf: settings),
                  let parsed = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw InstallError.unreadableSettings }
            root = parsed
            let stamp = ISO8601DateFormatter().string(from: now).replacingOccurrences(of: ":", with: "-")
            try fm.copyItem(at: settings, to: settings.deletingLastPathComponent().appendingPathComponent("settings.json.claudeisland-backup-\(stamp)"))
        }
        try fm.createDirectory(at: chain.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let existing = (root["statusLine"] as? [String: Any])?["command"] as? String,
           !existing.contains(flag), !existing.contains("statusline-probe") {
            try existing.write(to: chain, atomically: true, encoding: .utf8)
        }
        root["statusLine"] = ["type": "command", "command": command, "padding": 0, "refreshInterval": 60] as [String: Any]
        try fm.createDirectory(at: settings.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys]).write(to: settings, options: .atomic)
    }

    /// Removes Claude Island from the status line, restoring the user's previous command if any.
    public static func uninstall(settings: URL = settingsURL, chain: URL = chainURL) throws {
        guard let data = try? Data(contentsOf: settings),
              var root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        if let previous = try? String(contentsOf: chain, encoding: .utf8), !previous.isEmpty {
            root["statusLine"] = ["type": "command", "command": previous, "padding": 0] as [String: Any]
            try? FileManager.default.removeItem(at: chain)
        } else {
            root.removeValue(forKey: "statusLine")
        }
        try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys]).write(to: settings, options: .atomic)
    }
}

/// Claude subscription usage via the status line (default, within Anthropic's terms).
public struct ClaudeStatusLineUsageProvider: SubscriptionUsageProviding {
    public init() {}
    public func fetchUsage(for account: Account) async throws -> SubscriptionUsage {
        let dir = account.configDir ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude").path
        if let usage = ClaudeStatusLine.usage(configDir: dir) { return usage }
        throw ProviderError.decoding(ClaudeStatusLine.isInstalled()
            ? L("Waiting for Claude Code: limits appear after its next reply.")
            : L("Connect Claude Island to Claude Code in Settings to read your limits."))
    }
}
