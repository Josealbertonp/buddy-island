import Foundation

/// Reads OpenAI Codex CLI's local rollout files (read-only, no network):
/// `$CODEX_HOME/sessions/YYYY/MM/DD/rollout-<ts>-<uuid>.jsonl` (default `~/.codex`).
///
/// - Rate limits: `event_msg` → `token_count` → `rate_limits.primary/secondary`
///   (`used_percent` 0–100, `window_minutes`, `resets_at` epoch seconds; older builds wrote
///   `resets_in_seconds` relative to the line timestamp).
/// - Working vs. waiting: last lifecycle event `task_started` vs `task_complete` / `turn_aborted`.
/// - Title: `session_index.jsonl` thread name, else the first `user_message`.
public enum CodexLocal {
    public static func home(environment: [String: String] = ProcessInfo.processInfo.environment,
                            userHome: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        if let h = environment["CODEX_HOME"], !h.isEmpty { return URL(fileURLWithPath: h) }
        return userHome.appendingPathComponent(".codex")
    }

    public static func isInstalled(home: URL = home()) -> Bool {
        FileManager.default.fileExists(atPath: home.appendingPathComponent("sessions").path)
    }

    /// Newest rollout files first (looks at the last `days` date folders, plus the flat legacy layout).
    public static func recentRollouts(home: URL = home(), days: Int = 8, limit: Int = 40) -> [URL] {
        let sessions = home.appendingPathComponent("sessions")
        let fm = FileManager.default
        var dirs = [sessions]
        let cal = Calendar.current
        for d in 0..<days {
            guard let date = cal.date(byAdding: .day, value: -d, to: Date()) else { continue }
            let c = cal.dateComponents([.year, .month, .day], from: date)
            dirs.append(sessions.appendingPathComponent(String(format: "%04d/%02d/%02d", c.year!, c.month!, c.day!)))
        }
        var files: [(URL, Date)] = []
        for dir in dirs {
            guard let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey]) else { continue }
            for f in items where f.lastPathComponent.hasPrefix("rollout-") && f.pathExtension == "jsonl" {
                let m = (try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                files.append((f, m))
            }
        }
        return files.sorted { $0.1 > $1.1 }.prefix(limit).map(\.0)
    }

    // MARK: Parsing

    public struct Rollout: Equatable, Sendable {
        public var id: String?
        public var cwd: String?
        public var firstUserMessage: String?
        public var working: Bool?
        public var lastEventAt: Date?
        public var usage: SubscriptionUsage?
        public var planType: String?
    }

    /// Parses a rollout: metadata/first prompt from the head, state/limits from the tail.
    public static func read(_ url: URL, headBytes: Int = 64 * 1024, tailBytes: UInt64 = 512 * 1024) -> Rollout? {
        guard let h = FileHandle(forReadingAtPath: url.path) else { return nil }
        defer { try? h.close() }
        let head = h.readData(ofLength: headBytes)
        let size = (try? h.seekToEnd()) ?? 0
        try? h.seek(toOffset: size > tailBytes ? size - tailBytes : 0)
        let tail = h.readDataToEndOfFile()
        return parse(head: head, tail: tail)
    }

    static func lines(_ data: Data) -> [[String: Any]] {
        data.split(separator: UInt8(ascii: "\n")).compactMap { try? JSONSerialization.jsonObject(with: Data($0)) as? [String: Any] }
    }

    public static func parse(head: Data, tail: Data) -> Rollout {
        var r = Rollout()
        for line in lines(head) {
            let type = line["type"] as? String
            let payload = line["payload"] as? [String: Any] ?? [:]
            if type == "session_meta" {
                r.id = (payload["id"] as? String) ?? (payload["session_id"] as? String)
                r.cwd = payload["cwd"] as? String
            } else if r.firstUserMessage == nil, type == "event_msg", payload["type"] as? String == "user_message",
                      let m = payload["message"] as? String, !m.isEmpty {
                r.firstUserMessage = String(m.prefix(200))
            }
        }
        for line in lines(tail).reversed() {
            let payload = line["payload"] as? [String: Any] ?? [:]
            guard line["type"] as? String == "event_msg", let kind = payload["type"] as? String else { continue }
            let at = ISO8601.parse(line["timestamp"] as? String)
            if r.working == nil {
                switch kind {
                case "task_started", "turn_started": r.working = true; r.lastEventAt = at
                case "task_complete", "turn_complete", "turn_aborted": r.working = false; r.lastEventAt = at
                default: break
                }
            }
            if r.usage == nil, kind == "token_count", let limits = payload["rate_limits"] as? [String: Any] {
                r.usage = usage(from: limits, lineTime: at ?? Date())
                r.planType = limits["plan_type"] as? String
            }
            if r.working != nil && r.usage != nil { break }
        }
        return r
    }

    /// Maps Codex rate limits to session/weekly windows by their length.
    static func usage(from limits: [String: Any], lineTime: Date) -> SubscriptionUsage? {
        func num(_ a: Any?) -> Double? { (a as? NSNumber)?.doubleValue ?? (a as? String).flatMap(Double.init) }
        var windows: [UsageWindow] = []
        func window(_ obj: [String: Any]?, fallbackKind: UsageWindowKind) {
            guard let obj, let used = num(obj["used_percent"]) else { return }
            let minutes = num(obj["window_minutes"])
            var reset: Date?
            if let at = num(obj["resets_at"]) { reset = Date(timeIntervalSince1970: at) }
            else if let s = obj["resets_at"] as? String { reset = ISO8601.parse(s) }
            else if let rel = num(obj["resets_in_seconds"]) { reset = lineTime.addingTimeInterval(rel) }
            let kind: UsageWindowKind
            switch minutes {
            case let m? where m <= 6 * 60: kind = .session
            case let m? where m >= 6 * 24 * 60: kind = .weekly
            case let m?: kind = .other("\(Int(m / 60))h")
            case nil: kind = fallbackKind
            }
            windows.append(UsageWindow(kind: kind, utilization: used / 100, resetsAt: reset))
        }
        window(limits["primary"] as? [String: Any], fallbackKind: .session)
        window(limits["secondary"] as? [String: Any], fallbackKind: .weekly)
        // Very old builds (v0.40) wrote flat fields.
        if windows.isEmpty, let p = num(limits["primary_used_percent"]) {
            windows.append(UsageWindow(kind: .session, utilization: p / 100, resetsAt: nil))
            if let s = num(limits["secondary_used_percent"]) ?? num(limits["weekly_used_percent"]) {
                windows.append(UsageWindow(kind: .weekly, utilization: s / 100, resetsAt: nil))
            }
        }
        return windows.isEmpty ? nil : SubscriptionUsage(fetchedAt: lineTime, windows: windows)
    }

    /// Thread names the user set (`session_index.jsonl`, last entry wins).
    public static func threadNames(home: URL = home()) -> [String: String] {
        guard let data = FileManager.default.contents(atPath: home.appendingPathComponent("session_index.jsonl").path) else { return [:] }
        var names: [String: String] = [:]
        for line in lines(data) {
            if let id = line["id"] as? String, let n = line["thread_name"] as? String, !n.isEmpty { names[id] = n }
        }
        return names
    }
}

/// Codex plan usage from the newest rollout that recorded rate limits (local files only).
public struct CodexUsageProvider: SubscriptionUsageProviding {
    let home: URL
    public init(home: URL = CodexLocal.home()) { self.home = home }

    public func fetchUsage(for account: Account) async throws -> SubscriptionUsage {
        let dir = account.configDir.map(URL.init(fileURLWithPath:)) ?? home
        guard CodexLocal.isInstalled(home: dir) else { throw ProviderError.noCredential }
        for file in CodexLocal.recentRollouts(home: dir) {
            if let usage = CodexLocal.read(file)?.usage { return usage }
        }
        throw ProviderError.decoding(L("No Codex rate-limit data yet — use Codex once with your ChatGPT plan."))
    }
}
