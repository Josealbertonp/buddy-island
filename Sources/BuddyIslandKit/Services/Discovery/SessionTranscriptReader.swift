import Foundation

/// Reads the AI-generated title and last prompt of a Claude Code session from its transcript
/// (`<configDir>/projects/<encoded cwd>/<sessionId>.jsonl`). Read-only.
///
/// Transcripts can be tens of MB, so only the *tail* is read (Claude Code re-appends
/// `ai-title` / `last-prompt` records as the conversation grows) and results are cached
/// per file size, so unchanged files are never re-read.
public actor SessionTranscriptReader {
    public struct Info: Equatable, Sendable {
        public var title: String?
        public var lastPrompt: String?
    }

    private var cache: [String: (size: UInt64, info: Info)] = [:]
    private var pathCache: [String: String] = [:]
    private let tailBytes: UInt64

    public init(tailBytes: UInt64 = 384 * 1024) { self.tailBytes = tailBytes }

    /// Claude Code encodes the cwd by replacing every non-alphanumeric character with "-".
    public static func encode(cwd: String) -> String {
        String(cwd.map { $0.isLetter || $0.isNumber ? $0 : "-" })
    }

    public func info(for session: ClaudeSession) -> Info? {
        guard let sid = session.sessionId, let path = transcriptPath(for: session, sessionId: sid) else { return nil }
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let size = (attrs[.size] as? NSNumber)?.uint64Value else { return nil }
        if let c = cache[path], c.size == size { return c.info }
        let info = Self.parseTail(path: path, size: size, tailBytes: tailBytes)
        cache[path] = (size, info)
        return info
    }

    private func transcriptPath(for s: ClaudeSession, sessionId: String) -> String? {
        if let p = pathCache[sessionId], FileManager.default.fileExists(atPath: p) { return p }
        let projects = URL(fileURLWithPath: s.configDir).appendingPathComponent("projects")
        var candidates: [URL] = []
        if let cwd = s.cwd { candidates.append(projects.appendingPathComponent(Self.encode(cwd: cwd)).appendingPathComponent("\(sessionId).jsonl")) }
        for c in candidates where FileManager.default.fileExists(atPath: c.path) {
            pathCache[sessionId] = c.path; return c.path
        }
        // Fallback: look for the session file in any project folder.
        if let dirs = try? FileManager.default.contentsOfDirectory(at: projects, includingPropertiesForKeys: nil) {
            for d in dirs {
                let f = d.appendingPathComponent("\(sessionId).jsonl")
                if FileManager.default.fileExists(atPath: f.path) { pathCache[sessionId] = f.path; return f.path }
            }
        }
        return nil
    }

    static func parseTail(path: String, size: UInt64, tailBytes: UInt64) -> Info {
        guard let h = FileHandle(forReadingAtPath: path) else { return Info() }
        defer { try? h.close() }
        let start = size > tailBytes ? size - tailBytes : 0
        try? h.seek(toOffset: start)
        let data = h.readDataToEndOfFile()
        var info = Info()
        // Walk lines from the end; the newest record of each kind wins.
        let lines = data.split(separator: UInt8(ascii: "\n"))
        for line in lines.reversed() {
            if info.title != nil && info.lastPrompt != nil { break }
            // Cheap pre-filter before JSON parsing.
            guard line.count < 200_000,
                  let s = String(data: Data(line), encoding: .utf8),
                  s.contains("\"ai-title\"") || s.contains("\"custom-title\"") || s.contains("\"last-prompt\"") else { continue }
            guard let d = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any] else { continue }
            switch d["type"] as? String {
            case "custom-title" where info.title == nil:
                info.title = (d["customTitle"] as? String) ?? (d["title"] as? String)
            case "ai-title" where info.title == nil:
                info.title = d["aiTitle"] as? String
            case "last-prompt" where info.lastPrompt == nil:
                info.lastPrompt = (d["lastPrompt"] as? String).map { String($0.prefix(240)) }
            default: break
            }
        }
        return info
    }
}
