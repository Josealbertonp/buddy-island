import AppKit
import ClaudeIslandKit

// Claude Code status-line command: read the JSON on stdin, record limits, print one line. Must be fast.
if CommandLine.arguments.contains(ClaudeStatusLine.flag) {
    let input = FileHandle.standardInput.readDataToEndOfFile()
    print(ClaudeStatusLine.handle(stdin: input))
    exit(0)
}

if CommandLine.arguments.contains("--self-test") {
    let sem = DispatchSemaphore(value: 0)
    nonisolated(unsafe) var code: Int32 = 0
    Task.detached {
        code = await SelfTest.run()
        sem.signal()
    }
    sem.wait()
    exit(code)
}

// `--open-session <pid>`: runs the "Open" action for a live Claude Code session (QA for tab focusing).
if let i = CommandLine.arguments.firstIndex(of: "--open-session"), i + 1 < CommandLine.arguments.count,
   let pid = Int32(CommandLine.arguments[i + 1]) {
    Task { @MainActor in
        let home = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude").path
        guard var s = await ClaudeAccountDiscoveryProvider().scanSessions(configDirs: [home]).first(where: { $0.pid == pid }) else {
            print("session \(pid) not found"); exit(1)
        }
        if let info = await SessionTranscriptReader().info(for: s) { s.title = info.title }
        print("opening '\(s.displayTitle)' (status \(s.status ?? "?"))")
        print("result:", await SessionActions.open(s))
        exit(0)
    }
    RunLoop.main.run()
}

// `--connect-claude-code`: registers this app as Claude Code's status line (same as the Settings button).
if CommandLine.arguments.contains("--connect-claude-code") {
    do { try ClaudeStatusLine.install(); print("connected:", ClaudeStatusLine.command); exit(0) }
    catch { print("failed:", error); exit(1) }
}

if let i = CommandLine.arguments.firstIndex(of: "--mascot-sheet"), i + 1 < CommandLine.arguments.count {
    exit(MascotSheet.render(to: CommandLine.arguments[i + 1]) ? 0 : 1)
}

if let i = CommandLine.arguments.firstIndex(of: "--render-icon"), i + 1 < CommandLine.arguments.count {
    exit(MainActor.assumeIsolated { IconRenderer.render(to: CommandLine.arguments[i + 1]) } ? 0 : 1)
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
