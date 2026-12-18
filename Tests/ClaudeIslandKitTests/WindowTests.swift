import AppKit
import Testing
@testable import ClaudeIslandKit

@Suite("Island panel")
@MainActor
struct IslandPanelTests {
    @Test func sitsAboveMenuBarAndIsNotPushedDown() {
        let frame = CGRect(x: 100, y: 500, width: 600, height: 300)
        let panel = IslandPanel(frame: frame)
        // Regression: isFloatingPanel used to reset the level to .floating (below the menu bar).
        #expect(panel.level.rawValue > NSWindow.Level.mainMenu.rawValue)
        // Regression: AppKit pushed the window below the menu bar (Y = 33 instead of flush with the top).
        #expect(panel.constrainFrameRect(frame, to: NSScreen.main) == frame)
        // Key only while expanded (so SwiftUI buttons receive clicks).
        #expect(!panel.canBecomeKey)
        panel.allowsKey = true
        #expect(panel.canBecomeKey)
    }
}
