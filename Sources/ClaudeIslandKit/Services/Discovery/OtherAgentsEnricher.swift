import Foundation

/// Adds titles and precise state to process-detected agents from their local files (read-only).
/// Results are cached per file size so the 3-second session loop stays cheap.
public actor OtherAgentsEnricher {
    private var codexCache: [String: (size: UInt64, rollout: CodexLocal.Rollout)] = [:]
    private let codexHome: URL
    private let geminiHome: URL

    public init(codexHome: URL = CodexLocal.home(),
                geminiHome: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".gemini")) {
        self.codexHome = codexHome
        self.geminiHome = geminiHome
    }

    public func enrich(_ sessions: [ClaudeSession]) -> [ClaudeSession] {
        var out = sessions
        let codexIdx = out.indices.filter { out[$0].tool == .codex }
        if !codexIdx.isEmpty {
            let rollouts = recentCodexRollouts()
            let names = CodexLocal.threadNames(home: codexHome)
            for i in codexIdx {
                guard let cwd = out[i].cwd, let r = rollouts.first(where: { $0.cwd == cwd }) else { continue }
                out[i].title = r.id.flatMap { names[$0] } ?? r.firstUserMessage
                if let working = r.working {
                    out[i].status = working ? "busy" : "idle"
                    out[i].statusSince = r.lastEventAt ?? out[i].statusSince
                }
            }
        }
        for i in out.indices where out[i].tool == .gemini {
            if let cwd = out[i].cwd, let title = GeminiLocal.title(forProject: cwd, home: geminiHome) { out[i].title = title }
        }
        return out
    }

    private func recentCodexRollouts() -> [CodexLocal.Rollout] {
        CodexLocal.recentRollouts(home: codexHome, days: 3, limit: 12).compactMap { url in
            let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.uint64Value ?? 0
            if let c = codexCache[url.path], c.size == size { return c.rollout }
            guard let r = CodexLocal.read(url) else { return nil }
            codexCache[url.path] = (size, r)
            return r
        }
    }
}

/// Gemini CLI local chats: `~/.gemini/projects.json` maps project → slug;
/// chats live in `~/.gemini/tmp/<slug>/chats/session-*.jsonl`.
public enum GeminiLocal {
    public static func title(forProject cwd: String, home: URL) -> String? {
        guard let data = FileManager.default.contents(atPath: home.appendingPathComponent("projects.json").path),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let projects = root["projects"] as? [String: String],
              let slug = projects[cwd] else { return nil }
        let chats = home.appendingPathComponent("tmp/\(slug)/chats")
        guard let files = try? FileManager.default.contentsOfDirectory(at: chats, includingPropertiesForKeys: [.contentModificationDateKey]) else { return nil }
        let newest = files.filter { $0.lastPathComponent.hasPrefix("session-") && $0.pathExtension == "jsonl" }
            .max { (mtime($0) ?? .distantPast) < (mtime($1) ?? .distantPast) }
        guard let newest, let content = try? Data(contentsOf: newest) else { return nil }
        return parseTitle(content)
    }

    static func mtime(_ u: URL) -> Date? { try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }

    /// AI summary (`{"$set":{"summary":...}}`) if present, else the first user message text.
    public static func parseTitle(_ data: Data) -> String? {
        var summary: String?, firstUser: String?
        for raw in data.split(separator: UInt8(ascii: "\n")) {
            guard let line = try? JSONSerialization.jsonObject(with: Data(raw)) as? [String: Any] else { continue }
            if let set = line["$set"] as? [String: Any], let s = set["summary"] as? String, !s.isEmpty { summary = s }
            if firstUser == nil, line["type"] as? String == "user" {
                if let s = line["content"] as? String { firstUser = s }
                else if let parts = line["content"] as? [[String: Any]] { firstUser = parts.compactMap { $0["text"] as? String }.first }
            }
        }
        return (summary ?? firstUser).map { String($0.prefix(120)) }
    }
}
