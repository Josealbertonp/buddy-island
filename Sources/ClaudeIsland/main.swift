import AppKit
import ClaudeIslandKit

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
