import AppKit
import SwiftUI

/// Borderless, transparent, non-activating panel that floats above the menu bar at the notch.
final class IslandPanel: NSPanel {
    init(frame: CGRect) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        // NB: setting `isFloatingPanel` resets `level` to .floating (below the menu bar),
        // so the level must be assigned *after* it.
        isFloatingPanel = true
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        animationBehavior = .none
        isReleasedWhenClosed = false
        ignoresMouseEvents = true
    }

    /// AppKit normally pushes windows out of the menu-bar area; the island must sit flush with
    /// the top edge so it merges with the notch.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    /// Only while expanded: SwiftUI controls (buttons, scroll) need a key window to receive
    /// clicks. `.nonactivatingPanel` keeps the user's current app active meanwhile.
    var allowsKey = false
    override var canBecomeKey: Bool { allowsKey }
    override var canBecomeMain: Bool { false }
}

/// Hosting view that reacts to the first click even though the panel never becomes key.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class IslandWindowController {
    private let panel: IslandPanel
    private let vm: IslandViewModel
    private let model: AppModel
    private var monitors: [Any] = []
    private var collapseWork: DispatchWorkItem?
    private var hoverExpandWork: DispatchWorkItem?
    private var screenObserver: NSObjectProtocol?
    private var pointerTimer: Timer?
    /// Disables pointer-driven collapse (used by snapshot mode).
    var suppressAutoCollapse = false

    private let stats = SystemStatsMonitor()

    init(vm: IslandViewModel, model: AppModel, director: MascotDirector, openDashboard: @escaping () -> Void) {
        self.vm = vm
        self.model = model
        panel = IslandPanel(frame: vm.geometry.panelFrame)
        stats.sessionPIDs = { [weak model] in
            // Demo sessions have fictional PIDs; measure this app instead so the card isn't empty.
            Demo.isEnabled ? Array(repeating: getpid(), count: model?.activeSessions.count ?? 0)
                           : model?.activeSessions.map(\.pid) ?? []
        }
        let stats = self.stats   // capture the monitor, not the controller
        let root = LanguageRoot(model: model) {
            IslandView(vm: vm, model: model, director: director, stats: stats, openDashboard: openDashboard)
        }
        let host = FirstMouseHostingView(rootView: root)
        host.frame = CGRect(origin: .zero, size: vm.geometry.panelSize)
        host.autoresizingMask = [.width, .height]
        panel.contentView = host
        applyCollectionBehavior()

        vm.onModeChange = { [weak self] m in
            DiagLog.write("mode -> \(m)")
            guard let self else { return }
            // System stats are sampled only while someone can see them.
            if m == .expanded { self.stats.start() } else { self.stats.stop() }
            if m == .expanded {
                self.panel.allowsKey = true
                self.panel.makeKey()
            } else {
                self.panel.allowsKey = false
                if self.panel.isKeyWindow { self.panel.resignKey() }
            }
            self.updateMouseHandling()
        }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.reposition() } }
        installMonitors()
    }

    var hostView: NSView? { panel.contentView }

    /// Debug: synthesizes clicks inside the panel (no Accessibility needed) to test SwiftUI delivery.
    func debugClick(atPanelPoint p: CGPoint) {
        let content = panel.contentView!
        let hit = content.superview?.hitTest(p) ?? content.hitTest(p)
        var chain: [String] = []
        var v: NSView? = hit
        while let cur = v { chain.append(String(describing: type(of: cur))); v = cur.superview }
        DiagLog.write("debugClick at \(p) key=\(panel.isKeyWindow) ignores=\(panel.ignoresMouseEvents) hit=\(chain.joined(separator: " < "))")
        @MainActor func ev(_ t: NSEvent.EventType) -> NSEvent? {
            NSEvent.mouseEvent(with: t, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
        }
        // Queue the mouse-up first: controls run a tracking loop that waits for it.
        if let up = ev(.leftMouseUp) { NSApp.postEvent(up, atStart: false) }
        if let down = ev(.leftMouseDown) { panel.sendEvent(down) }
    }

    func show() {
        reposition()
        panel.orderFrontRegardless()
    }

    func applyCollectionBehavior() {
        var b: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        if !model.settings.hideWhenFullscreen { b.insert(.fullScreenAuxiliary) }
        panel.collectionBehavior = b
    }

    /// Picks the screen according to preference: the notched built-in display first.
    func targetScreen() -> NSScreen? {
        let screens = NSScreen.screens
        let builtIn = screens.first { $0.safeAreaInsets.top > 0 }
            ?? screens.first { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber).map { CGDisplayIsBuiltin($0.uint32Value) != 0 } ?? false }
        switch model.settings.screen {
        case .automatic: return builtIn ?? NSScreen.main ?? screens.first
        case .builtIn: return builtIn ?? NSScreen.main
        case .main: return screens.first
        }
    }

    func reposition() {
        guard let screen = targetScreen() else { return }
        let geo = NotchGeometry.of(screen)
        vm.geometry = geo
        panel.setFrame(geo.panelFrame, display: true)
        DiagLog.write("screen \(screen.localizedName) frame=\(screen.frame) notch=\(geo.hasNotch) w=\(geo.notchWidth) panel=\(geo.panelFrame)")
        Log.window.info("Island on screen \(screen.localizedName, privacy: .public) notch=\(geo.hasNotch) width=\(geo.notchWidth)")
        updateMouseHandling()
    }

    // MARK: Mouse handling (click-through outside the island)

    private func installMonitors() {
        // Pointer polling (10×/s) is the source of truth for click-through. Global mouse-moved
        // monitors alone can miss events (e.g. over the menu bar), which left the island
        // ignoring clicks. Reading the cursor position is cheap.
        pointerTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateMouseHandling() }
        }
        // Clicks on the island are handled in AppKit, so opening never depends on SwiftUI
        // gesture delivery inside a panel that never becomes key.
        if let d = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown], handler: { [weak self] e in
            MainActor.assumeIsolated {
                guard let self, e.window === self.panel else { return }
                let inside = self.mouseInIsland(margin: 0)
                DiagLog.write("click inside=\(inside) mode=\(self.vm.mode) mouse=\(NSEvent.mouseLocation) island=\(self.vm.geometry.islandRect(for: self.vm.mode))")
                // Actionable peeks (e.g. "Permitir") are handled by the SwiftUI tap instead.
                if inside, self.vm.mode != .expanded, !(self.vm.mode == .peek && self.vm.peek?.action != nil) { self.vm.expand() }
            }
            return e
        }) { monitors.append(d) }

        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        if let g = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.updateMouseHandling() }
        }) { monitors.append(g) }
        if let l = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] e in
            MainActor.assumeIsolated { self?.updateMouseHandling() }
            return e
        }) { monitors.append(l) }
        // Clicking anywhere outside an expanded island collapses it.
        if let c = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.vm.mode == .expanded, !self.suppressAutoCollapse, !self.mouseInIsland(margin: 0) else { return }
                self.vm.collapse()
            }
        }) { monitors.append(c) }
    }

    private func mouseInIsland(margin: CGFloat) -> Bool {
        vm.geometry.islandRect(for: vm.mode).insetBy(dx: -margin, dy: -margin).contains(NSEvent.mouseLocation)
    }

    private func updateMouseHandling() {
        let inside = mouseInIsland(margin: vm.mode == .expanded ? 4 : 0)
        if panel.ignoresMouseEvents == inside {
            panel.ignoresMouseEvents = !inside
            DiagLog.write("accepts mouse: \(inside) mouse=\(NSEvent.mouseLocation) island=\(vm.geometry.islandRect(for: vm.mode))")
        }

        // Expanded island collapses shortly after the pointer leaves it.
        if vm.mode == .expanded && !suppressAutoCollapse {
            if inside { collapseWork?.cancel(); collapseWork = nil }
            else if collapseWork == nil {
                let w = DispatchWorkItem { [weak self] in
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        self.collapseWork = nil
                        if self.vm.mode == .expanded && !self.mouseInIsland(margin: 4) { self.vm.collapse() }
                    }
                }
                collapseWork = w
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.4, execute: w)
            }
        }

        // Optional hover-to-expand.
        if model.settings.expandOnHover, vm.mode == .compact {
            if inside, hoverExpandWork == nil {
                let w = DispatchWorkItem { [weak self] in
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        self.hoverExpandWork = nil
                        if self.vm.mode == .compact && self.mouseInIsland(margin: 0) { self.vm.expand() }
                    }
                }
                hoverExpandWork = w
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: w)
            } else if !inside { hoverExpandWork?.cancel(); hoverExpandWork = nil }
        }
    }
}
