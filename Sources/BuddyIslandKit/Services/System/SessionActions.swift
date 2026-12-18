import AppKit
import Foundation

/// User actions on a Claude Code session: bring it to front, or end it.
@MainActor
public enum SessionActions {
    public enum OpenResult: Equatable, Sendable { case focusedTab(String), activatedApp(String), notFound }

    /// Human-readable hint shown in the island after "Open".
    public static func hint(for result: OpenResult, session: ClaudeSession) -> String? {
        switch result {
        case .focusedTab: return nil
        case .activatedApp(let app):
            return L("%@ opened — the session is in the “%@” tab", app, session.displayTitle)
                + (AXTabFocuser.isTrusted ? "." : L(". Click here to let me switch tabs for you."))
        case .notFound: return L("Couldn't find this session's terminal.")
        }
    }

    /// Activates the app hosting the session. For Terminal and iTerm2 it also selects the exact
    /// tab via its TTY (asks once for Automation permission). Other hosts (Warp, editors…) are
    /// brought to front — they don't expose tab selection to other apps.
    @discardableResult
    public static func open(_ session: ClaudeSession) async -> OpenResult {
        guard session.isAlive, let app = ProcessInspector.hostApp(of: session.pid) else { return .notFound }
        let name = app.localizedName ?? "Terminal"
        if let tty = ProcessInspector.ttyPath(of: session.pid), let script = tabScript(bundleID: app.bundleIdentifier, tty: tty) {
            var error: NSDictionary?
            let result = NSAppleScript(source: script)?.executeAndReturnError(&error)
            if error == nil, result?.booleanValue == true {
                DiagLog.write("open session \(session.pid): focused tab in \(name)")
                return .focusedTab(name)
            }
            DiagLog.write("open session \(session.pid): tab focus unavailable in \(name) (\(error?[NSAppleScript.errorNumber] ?? "nil"))")
        }
        // Apps without a tab API (Warp, Ghostty, editors…): try Accessibility, if permitted.
        // Prefer the conversation title; the folder name could match an unrelated tab.
        let hints = session.title.map { [$0] } ?? [session.name, session.projectName].compactMap { $0 }
        if await AXTabFocuser.focus(app: app, hints: hints) {
            DiagLog.write("open session \(session.pid): focused via accessibility in \(name)")
            return .focusedTab(name)
        }
        app.activate()
        DiagLog.write("open session \(session.pid): activated \(name) (ax trusted=\(AXTabFocuser.isTrusted))")
        return .activatedApp(name)
    }

    static func tabScript(bundleID: String?, tty: String) -> String? {
        let t = tty.replacingOccurrences(of: "\"", with: "")
        switch bundleID {
        case "com.apple.Terminal":
            return """
            tell application "Terminal"
                repeat with w in windows
                    repeat with t in tabs of w
                        if tty of t is "\(t)" then
                            set selected of t to true
                            set index of w to 1
                            activate
                            return true
                        end if
                    end repeat
                end repeat
            end tell
            return false
            """
        case "com.googlecode.iterm2":
            return """
            tell application "iTerm2"
                repeat with w in windows
                    repeat with t in tabs of w
                        repeat with s in sessions of t
                            if tty of s is "\(t)" then
                                select w
                                tell t to select
                                tell s to select
                                activate
                                return true
                            end if
                        end repeat
                    end repeat
                end repeat
            end tell
            return false
            """
        default:
            return nil
        }
    }

    public enum EndResult: Equatable, Sendable { case ended, stillRunning, notRunning, refused(String) }

    /// Ends a session gracefully (SIGTERM, like closing the terminal) or forcefully (SIGKILL).
    /// Waits up to `timeout` for the process to exit.
    public static func end(_ session: ClaudeSession, force: Bool, timeout: TimeInterval = 3) async -> EndResult {
        switch ProcessInspector.signal(session.pid, force ? SIGKILL : SIGTERM, expectedName: "claude") {
        case .failure(.notRunning): return .notRunning
        case .failure(.unexpectedProcess(let n)): return .refused(L("PID %@ now belongs to “%@”, not Claude Code.", "\(session.pid)", n))
        case .failure(.failed(let e)): return .refused(L("Failed to send signal (errno %@).", "\(e)"))
        case .success: break
        }
        DiagLog.write("end session \(session.pid) force=\(force)")
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if !ProcessInspector.isAlive(session.pid) { return .ended }
            try? await Task.sleep(for: .milliseconds(150))
        }
        return ProcessInspector.isAlive(session.pid) ? .stillRunning : .ended
    }
}
