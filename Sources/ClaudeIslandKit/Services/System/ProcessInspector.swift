import AppKit
import Darwin

/// Small, safe process utilities (same-user processes only; no elevated privileges).
public enum ProcessInspector {
    private static func info(_ pid: pid_t) -> kinfo_proc? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
        return info
    }

    public static func parentPID(of pid: pid_t) -> pid_t? {
        guard let i = info(pid) else { return nil }
        let p = i.kp_eproc.e_ppid
        return p > 0 ? p : nil
    }

    /// Short command name (e.g. "claude").
    public static func name(of pid: pid_t) -> String? {
        guard var i = info(pid) else { return nil }
        let n = withUnsafePointer(to: &i.kp_proc.p_comm) {
            $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXCOMLEN) + 1) { String(cString: $0) }
        }
        return n.isEmpty ? nil : n
    }

    /// Controlling terminal device, e.g. "/dev/ttys003".
    public static func ttyPath(of pid: pid_t) -> String? {
        guard let i = info(pid) else { return nil }
        let dev = i.kp_eproc.e_tdev
        guard dev != UInt32(bitPattern: -1), let name = devname(dev_t(dev), S_IFCHR) else { return nil }
        return "/dev/" + String(cString: name)
    }

    /// First GUI app up the parent chain (the terminal or editor hosting the session).
    /// NSRunningApplication lookups are thread-safe, so this is callable from any context.
    public static func hostApp(of pid: pid_t) -> NSRunningApplication? {
        var current: pid_t? = pid
        for _ in 0..<12 {
            guard let p = current, p > 1 else { return nil }
            if let app = NSRunningApplication(processIdentifier: p), app.activationPolicy == .regular { return app }
            current = parentPID(of: p)
        }
        return nil
    }

    public static func isAlive(_ pid: pid_t) -> Bool {
        kill(pid, 0) == 0 || errno == EPERM
    }

    public enum TerminateError: Error, Equatable { case notRunning, unexpectedProcess(String), failed(Int32) }

    /// Sends a signal only if the process still has the expected name (guards against PID reuse).
    public static func signal(_ pid: pid_t, _ sig: Int32, expectedName: String) -> Result<Void, TerminateError> {
        guard pid > 1, pid != getpid() else { return .failure(.unexpectedProcess("pid inválido")) }
        guard isAlive(pid), let n = name(of: pid) else { return .failure(.notRunning) }
        guard n.lowercased().contains(expectedName.lowercased()) else { return .failure(.unexpectedProcess(n)) }
        return kill(pid, sig) == 0 ? .success(()) : .failure(.failed(errno))
    }
}
