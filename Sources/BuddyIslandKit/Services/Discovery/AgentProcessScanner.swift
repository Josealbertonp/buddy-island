import Darwin
import Foundation

/// Finds AI coding agents that don't publish session files (Codex, Gemini CLI, Cursor's agent) by
/// looking at running processes, and infers working/waiting from CPU activity between scans.
/// Read-only: it only reads process metadata (name, arguments, cwd, CPU time).
public actor AgentProcessScanner {
    struct Sample { var cpuNanos: UInt64; var at: Date; var working: Bool; var since: Date; var streak = 0 }
    /// Hysteresis: consecutive busy samples to start "working", idle samples to stop.
    static let samplesToStart = 2, samplesToStop = 3
    private var samples: [pid_t: Sample] = [:]
    /// CPU share above which an agent counts as "working".
    let busyThreshold: Double

    public init(busyThreshold: Double = 0.04) { self.busyThreshold = busyThreshold }

    /// Which tool a process belongs to, from its executable name and arguments.
    public static func classify(name: String, args: [String]) -> AITool? {
        // Node-based CLIs report "node" as the process name; the real tool is argv[0] or argv[1].
        let exe = (args.first.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "").lowercased()
        let n = name.lowercased() == "node" && !exe.isEmpty && exe != "node" ? exe : name.lowercased()
        let joined = args.joined(separator: " ").lowercased()
        // Claude Code is handled by its own session files.
        if n.hasPrefix("claude") || joined.contains("@anthropic-ai/claude-code") { return nil }
        if n == "codex" || n.hasPrefix("codex-") || joined.contains("@openai/codex") { return .codex }
        if n == "gemini" || joined.contains("@google/gemini-cli") || joined.contains("/gemini-cli/")
            || args.dropFirst().first.map({ $0.hasSuffix("/gemini") }) == true { return .gemini }
        // Cursor's agent CLI; since the Grok merge it ships as `grok` (alias `gork`), and the running
        // binary is named `agent-host-<version>`, so the command name in argv[0] decides.
        // The Cursor IDE keeps its own copy running in the background (not a terminal session).
        if joined.contains("anysphere.cursor-agent-worker") || joined.contains("/cursor.app/contents/") { return nil }
        let cursorNames: Set<String> = ["cursor-agent", "grok", "gork"]
        if n.hasPrefix("cursor-agent") || cursorNames.contains(n) || cursorNames.contains(exe) { return .cursor }
        return nil
    }

    public func scan(now: Date = Date()) -> [ClaudeSession] {
        var result: [ClaudeSession] = []
        var alive = Set<pid_t>()
        for pid in Self.allPIDs() where pid > 1 && pid != getpid() {
            guard let name = ProcessInspector.name(of: pid) else { continue }
            let args = Self.arguments(of: pid)
            guard let tool = Self.classify(name: name, args: args) else { continue }
            // Skip helper children of an agent we already counted (same tool as the parent).
            if let parent = ProcessInspector.parentPID(of: pid), let pn = ProcessInspector.name(of: parent),
               Self.classify(name: pn, args: Self.arguments(of: parent)) == tool { continue }
            alive.insert(pid)

            let cpu = Self.cpuNanos(of: pid)
            var s = samples[pid] ?? Sample(cpuNanos: cpu, at: now, working: false, since: now)
            let dt = now.timeIntervalSince(s.at)
            if dt > 0.5 {
                let share = Double(cpu &- s.cpuNanos) / 1e9 / dt
                let busyNow = share >= busyThreshold
                // Count consecutive samples that disagree with the current state; flip only after a streak,
                // so short CPU spikes (e.g. a background worker) don't flicker the mascot.
                s.streak = busyNow != s.working ? s.streak + 1 : 0
                if s.streak >= (s.working ? Self.samplesToStop : Self.samplesToStart) {
                    s.working.toggle(); s.since = now; s.streak = 0
                }
                s.cpuNanos = cpu; s.at = now
            }
            samples[pid] = s

            let cwd = Self.cwd(of: pid)
            result.append(ClaudeSession(
                pid: pid, sessionId: "\(tool.rawValue)-\(pid)", name: tool.displayName, cwd: cwd,
                status: s.working ? "busy" : "idle", kind: "process", entrypoint: name,
                statusSince: s.since, configDir: "process:\(tool.rawValue)", isAlive: true, tool: tool))
        }
        samples = samples.filter { alive.contains($0.key) }
        return result
    }

    // MARK: libproc helpers

    static func allPIDs() -> [pid_t] {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(count) + 64)
        let n = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        return Array(pids.prefix(Int(max(0, n))))
    }

    static func cpuNanos(of pid: pid_t) -> UInt64 {
        var info = proc_taskinfo()
        let size = Int32(MemoryLayout<proc_taskinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &info, size) == size else { return 0 }
        // Mach absolute time units → nanoseconds.
        var tb = mach_timebase_info_data_t()
        mach_timebase_info(&tb)
        let ticks = info.pti_total_user &+ info.pti_total_system
        return tb.denom == 0 ? ticks : ticks &* UInt64(tb.numer) / UInt64(tb.denom)
    }

    static func cwd(of pid: pid_t) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafePointer(to: &info.pvi_cdir.vip_path) {
            $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) }
        }
        return path.isEmpty ? nil : path
    }

    /// argv of a same-user process (KERN_PROCARGS2).
    static func arguments(of pid: pid_t) -> [String] {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 0 else { return [] }
        var buf = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buf, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return [] }
        let argc = buf.withUnsafeBytes { $0.load(as: Int32.self) }
        var i = MemoryLayout<Int32>.size
        while i < size && buf[i] != 0 { i += 1 }          // executable path
        while i < size && buf[i] == 0 { i += 1 }          // padding
        var args: [String] = []
        var start = i
        while i < size && args.count < Int(argc) {
            if buf[i] == 0 {
                args.append(String(decoding: buf[start..<i], as: UTF8.self))
                start = i + 1
            }
            i += 1
        }
        return args
    }
}
