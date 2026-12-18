import AppKit
import ApplicationServices

/// Focuses a terminal tab through the macOS Accessibility API, for apps that don't expose tab
/// selection to AppleScript (Warp, Ghostty, editors…). Needs the user's Accessibility permission.
///
/// Strategy: walk the app's AX tree (bounded), find a tab-like element whose title contains one
/// of the hints (Claude Code puts the conversation title in the terminal title) and press it.
@MainActor
public enum AXTabFocuser {
    public static var isTrusted: Bool { AXIsProcessTrusted() }

    /// Shows the system prompt that sends the user to Privacy & Security → Accessibility.
    public static func requestPermission() {
        let key = "AXTrustedCheckOptionPrompt" as CFString
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    /// Registers Claude Island in the Accessibility list (so the user only has to flip the switch)
    /// and opens System Settings → Privacy & Security → Accessibility.
    public static func openSettings() {
        let key = "AXTrustedCheckOptionPrompt" as CFString
        _ = AXIsProcessTrustedWithOptions([key: false] as CFDictionary)   // adds the app to the list, no extra alert
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
        DiagLog.write("opened Accessibility settings")
    }

    /// Lowercased letters/digits only — ignores spaces, accents and status glyphs like ◐ ✳.
    nonisolated static func normalize(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .filter { $0.isLetter || $0.isNumber }
    }

    nonisolated static func titleMatches(_ title: String, needles: [String]) -> Bool {
        let t = normalize(title)
        return !t.isEmpty && needles.contains { t.contains($0) }
    }

    /// Menu items that switch to the next tab in common terminals/editors.
    static let nextTabMenuTitles = ["Switch to Next Tab", "Select Next Tab", "Show Next Tab", "Next Tab"]

    private static func attr(_ e: AXUIElement, _ name: String) -> AnyObject? {
        var v: AnyObject?
        return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
    }

    private static func focusedWindowTitle(_ root: AXUIElement) -> String {
        guard let w = attr(root, kAXFocusedWindowAttribute) else { return "" }
        return attr(w as! AXUIElement, kAXTitleAttribute) as? String ?? ""
    }

    private static func menuItem(_ root: AXUIElement, titles: [String]) -> AXUIElement? {
        guard let barObj = attr(root, kAXMenuBarAttribute) else { return nil }
        let bar = barObj as! AXUIElement
        for item in attr(bar, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
            for menu in attr(item, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
                for mi in attr(menu, kAXChildrenAttribute) as? [AXUIElement] ?? []
                where titles.contains(attr(mi, kAXTitleAttribute) as? String ?? "") { return mi }
            }
        }
        return nil
    }

    /// Brings the session's tab to front in apps without a tab API (e.g. Warp):
    /// 1. a window whose title is the session → raise it;
    /// 2. otherwise cycle tabs with the app's "Next Tab" menu item, watching the window title
    ///    (Claude Code sets it to the conversation title), and stop on a match or after a full loop.
    public static func focus(app: NSRunningApplication, hints: [String]) async -> Bool {
        guard isTrusted else { return false }
        let needles = hints.map(normalize).filter { $0.count >= 3 }
        guard !needles.isEmpty else { return false }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        app.activate()
        try? await Task.sleep(for: .milliseconds(150))

        for w in attr(root, kAXWindowsAttribute) as? [AXUIElement] ?? [] {
            let title = attr(w, kAXTitleAttribute) as? String ?? ""
            if titleMatches(title, needles: needles) {
                AXUIElementPerformAction(w, kAXRaiseAction as CFString)
                AXUIElementSetAttributeValue(w, kAXMainAttribute as CFString, kCFBooleanTrue)
                DiagLog.write("ax focus: window '\(title.prefix(50))'")
                return true
            }
        }

        guard let next = menuItem(root, titles: nextTabMenuTitles) else {
            DiagLog.write("ax focus: no next-tab menu item in \(app.localizedName ?? "?")")
            return false
        }
        let start = focusedWindowTitle(root)
        var seen: [String] = [start]
        for _ in 0..<30 {
            AXUIElementPerformAction(next, kAXPressAction as CFString)
            try? await Task.sleep(for: .milliseconds(180))
            let title = focusedWindowTitle(root)
            if titleMatches(title, needles: needles) {
                DiagLog.write("ax focus: tab '\(title.prefix(50))' after \(seen.count) step(s)")
                return true
            }
            if title == start { break }      // full loop, back where we started
            seen.append(title)
        }
        DiagLog.write("ax focus: no tab matched \(needles); tabs=\(seen.map { String($0.prefix(30)) })")
        return false
    }
}
