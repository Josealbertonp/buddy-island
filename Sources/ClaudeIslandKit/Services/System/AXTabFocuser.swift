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

    public static func focus(app: NSRunningApplication, hints: [String]) -> Bool {
        guard isTrusted else { return false }
        let needles = hints.map { $0.lowercased().trimmingCharacters(in: .whitespaces) }.filter { $0.count >= 3 }
        guard !needles.isEmpty else { return false }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        var visited = 0
        var seenTitles: [String] = []

        func attr(_ e: AXUIElement, _ name: String) -> AnyObject? {
            var v: AnyObject?
            return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
        }

        // Breadth-first, bounded, so a huge tree can never hang the UI.
        var queue: [(AXUIElement, Int)] = [(root, 0)]
        while !queue.isEmpty, visited < 3000 {
            let (e, depth) = queue.removeFirst()
            visited += 1
            let role = attr(e, kAXRoleAttribute) as? String ?? ""
            let title = [attr(e, kAXTitleAttribute), attr(e, kAXDescriptionAttribute), attr(e, kAXValueAttribute)]
                .compactMap { $0 as? String }.first { !$0.isEmpty } ?? ""
            if !title.isEmpty && seenTitles.count < 40 && ["AXRadioButton", "AXTab", "AXButton", "AXWindow", "AXStaticText"].contains(role) {
                seenTitles.append("\(role):\(title.prefix(40))")
            }
            let lower = title.lowercased()
            if !lower.isEmpty, needles.contains(where: { lower.contains($0) }) {
                if role == "AXWindow" {
                    AXUIElementPerformAction(e, kAXRaiseAction as CFString)
                    app.activate()
                    DiagLog.write("ax focus: raised window '\(title.prefix(50))'")
                    return true
                }
                if ["AXRadioButton", "AXTab", "AXButton"].contains(role),
                   AXUIElementPerformAction(e, kAXPressAction as CFString) == .success {
                    app.activate()
                    DiagLog.write("ax focus: pressed \(role) '\(title.prefix(50))'")
                    return true
                }
            }
            if depth < 10, let children = attr(e, kAXChildrenAttribute) as? [AXUIElement] {
                queue.append(contentsOf: children.map { ($0, depth + 1) })
            }
        }
        DiagLog.write("ax focus: no match for \(needles) in \(visited) nodes; seen=\(seenTitles)")
        return false
    }
}
