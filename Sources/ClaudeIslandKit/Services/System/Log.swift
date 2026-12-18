import Foundation
import os

/// Central logging. Never pass credentials, tokens or Authorization headers to these loggers.
public enum Log {
    private static let subsystem = "dev.claudeisland.app"
    public static let app = Logger(subsystem: subsystem, category: "app")
    public static let window = Logger(subsystem: subsystem, category: "window")
    public static let usage = Logger(subsystem: subsystem, category: "usage")
    public static let discovery = Logger(subsystem: subsystem, category: "discovery")
    public static let db = Logger(subsystem: subsystem, category: "database")
    public static let mascot = Logger(subsystem: subsystem, category: "mascot")

    /// Removes anything that looks like a secret from free text before logging.
    public static func redact(_ text: String) -> String {
        let patterns = [
            #"sk-ant-[A-Za-z0-9_\-]+"#,
            #"(?i)bearer\s+[A-Za-z0-9_\-\.]+"#,
            #"(?i)"(accessToken|refreshToken|access_token|refresh_token)"\s*:\s*"[^"]*""#,
        ]
        var out = text
        for p in patterns {
            out = out.replacingOccurrences(of: p, with: "[REDACTED]", options: .regularExpression)
        }
        return out
    }
}

/// Small append-only diagnostics file (~/Library/Logs/ClaudeIsland/island.log) for UI/window
/// events. Never receives credentials. Rotates at 512 KB.
public enum DiagLog {
    private static let url: URL = {
        let dir = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0].appendingPathComponent("Logs/ClaudeIsland")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("island.log")
    }()
    private static let queue = DispatchQueue(label: "dev.claudeisland.diaglog")

    public static func write(_ message: String) {
        let line = "\(ISO8601DateFormatter().string(from: Date())) \(Log.redact(message))\n"
        queue.async {
            if let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue, size > 512_000 {
                try? FileManager.default.removeItem(at: url)
            }
            if let h = try? FileHandle(forWritingTo: url) {
                h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close()
            } else {
                try? Data(line.utf8).write(to: url)
            }
        }
    }
}
