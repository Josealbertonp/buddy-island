import AppKit
import SwiftUI

/// Composition root: builds persistence, services, the island, the mascot and the dashboard.
@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate {
    private var model: AppModel!
    private var director: MascotDirector!
    private var islandVM: IslandViewModel!
    private var island: IslandWindowController!
    private var dashboardWindow: NSWindow?
    private let dashboardNav = DashboardNavigation()
    private var statusItem: NSStatusItem!
    private let notifications = NotificationService()

    public override init() { super.init() }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        if !Demo.isEnabled {
            LegacyMigration.migrateData()
            LegacyMigration.retireOldApp()
        }
        if Demo.isEnabled {
            // Fictional data only: in-memory DB, fake providers, no Keychain/Claude Code access.
            let db = try! Database.inMemory()
            Self.migrateSync(db)
            model = AppModel(database: db, keychain: KeychainStore(service: "dev.buddyisland.demo"),
                             subscriptionProvider: Demo.Subscription(), discovery: Demo.Discovery(), agentScanner: nil)
        } else {
            model = AppModel(database: Self.openDatabase())
        }
        director = MascotDirector()
        let screen = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens[0]
        islandVM = IslandViewModel(geometry: NotchGeometry.of(screen))
        island = IslandWindowController(vm: islandVM, model: model, director: director) { [weak self] in self?.showDashboard() }

        wire()
        setupStatusItem()
        island.show()
        director.start()

        Task {
            await model.start()
            director.apply(settings: model.settings.mascot)
            island.applyCollectionBehavior()
            island.reposition()
            if model.settings.nativeNotifications && !Demo.isEnabled { notifications.requestAuthorization() }
            if CommandLine.arguments.contains("--click-test-min") {
                for variant in ["panel-nonactivating", "panel-plain"] {
                    let style: NSWindow.StyleMask = variant == "panel-plain" ? [.borderless] : [.borderless, .nonactivatingPanel]
                    let p = DebugPanel(contentRect: CGRect(x: 300, y: 300, width: 200, height: 100), styleMask: style, backing: .buffered, defer: false)
                    p.contentView = FirstMouseHostingView(rootView: Button("Test") { DiagLog.write("MIN BUTTON FIRED \(variant)") }.frame(width: 200, height: 100))
                    p.orderFrontRegardless(); p.makeKey()
                    try? await Task.sleep(for: .seconds(0.5))
                    @MainActor func ev(_ t: NSEvent.EventType) -> NSEvent { NSEvent.mouseEvent(with: t, location: CGPoint(x: 100, y: 50), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: p.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)! }
                    NSApp.postEvent(ev(.leftMouseUp), atStart: false)
                    p.sendEvent(ev(.leftMouseDown))
                    try? await Task.sleep(for: .seconds(0.5))
                    DiagLog.write("min test \(variant) done key=\(p.isKeyWindow)")
                    p.orderOut(nil)
                }
                NSApp.terminate(nil); return
            }
            if CommandLine.arguments.contains("--click-test") {
                island.suppressAutoCollapse = true
                islandVM.expand()
                try? await Task.sleep(for: .seconds(1.5))
                let host = island.hostView!.bounds
                // Header row centre (non-flipped window coords) and the three trailing buttons.
                let y = host.height - islandVM.geometry.topHeight / 2
                let right = (host.width + islandVM.size.width) / 2 - IslandShape.flare - 18
                for x in [right - 11 - 60, right - 11 - 30, right - 11] {
                    islandVM.expand()
                    try? await Task.sleep(for: .seconds(0.8))
                    island.debugClick(atPanelPoint: CGPoint(x: x, y: y))
                    try? await Task.sleep(for: .seconds(0.8))
                    DiagLog.write("after click mode=\(islandVM.mode)")
                }
                // A click in the body (should log a SwiftUI tap).
                island.debugClick(atPanelPoint: CGPoint(x: host.width / 2, y: host.height - 120))
                try? await Task.sleep(for: .seconds(1))
                NSApp.terminate(nil)
                return
            }
            // `--language pt|en` (screenshots / QA): overrides the interface language.
            if let i = CommandLine.arguments.firstIndex(of: "--language"), i + 1 < CommandLine.arguments.count {
                model.settings.language = CommandLine.arguments[i + 1].hasPrefix("pt") ? .portuguese : .english
            }
            if Demo.isEnabled {
                for a in Demo.accounts { await model.add(a) }
                await model.refreshSessions()
            }
            runEasterEggIfNeeded()
            setupUpdates()
            ClaudeUsageSource.current = model.settings.claudeUsageSource
            // If the app moved (e.g. installed into /Applications by an update), fix the status-line path.
            if ClaudeStatusLine.isInstalled(),
               ClaudeStatusLine.currentCommand(settings: ClaudeStatusLine.settingsURL) != ClaudeStatusLine.command {
                try? ClaudeStatusLine.install()
            }
            offerClaudeCodeConnectionIfNeeded()
            // QA: `--install-update` checks and installs the latest release without clicking.
            if CommandLine.arguments.contains("--install-update") {
                await model.updates.check(manual: true)
                if let r = model.updates.available { await model.updates.install(r) }
            }
            if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 1 < CommandLine.arguments.count {
                await runSnapshots(to: CommandLine.arguments[i + 1])
                return
            }
            if model.accounts.isEmpty { showDashboard(page: .accounts) }
        }
    }

    public func applicationWillTerminate(_ notification: Notification) { model?.stop() }

    private func wire() {
        model.onAlert = { [weak self] alert in
            guard let self else { return }
            self.director.handle(alert: alert)
            if self.model.settings.islandNotifications {
                self.islandVM.present(PeekContent(title: alert.title, message: self.director.bubble?.text ?? alert.message,
                                                  symbol: alert.kind.symbol, level: self.levelFor(alert), duration: 7))
            }
            if self.model.settings.nativeNotifications { self.notifications.post(alert) }
        }
        model.onStateChanged = { [weak self] in
            guard let self else { return }
            self.director.setTool(self.model.activeTool)
            self.director.update(level: self.model.displayLevel, busySessions: self.model.busySessions)
            self.updateStatusIcon()
        }
        model.onSettingsChanged = { [weak self] s in
            guard let self else { return }
            if L10n.language != s.language {
                // Views re-render through LanguageRoot; AppKit menus are rebuilt here.
                L10n.language = s.language
                self.buildStatusMenu()
                self.updateStatusIcon()
            }
            self.director.apply(settings: s.mascot)
            self.island.applyCollectionBehavior()
            self.island.reposition()
            if s.nativeNotifications { self.notifications.requestAuthorization() }
            if s.autoCheckUpdates && !Demo.isEnabled {
                self.model.updates.startAutomaticChecks { [weak self] in self?.model.settings.skippedUpdateVersion }
            } else {
                self.model.updates.stopAutomaticChecks()
            }
        }
        director.onSpeech = { [weak self] line in
            guard let self, line.category.isAmbient || line.category == .clicked,
                  self.model.settings.mascot.showBubbleInCompact else { return }
            self.islandVM.present(PeekContent(title: nil, message: line.text, symbol: nil,
                                              level: self.model.primaryLevel, duration: line.duration))
        }
    }

    private func levelFor(_ alert: IslandAlert) -> UsageLevel {
        switch alert.kind {
        case .limitReached: .sleeping
        case .usage90, .remaining20, .authFailed, .disconnected: .red
        case .usage80, .weeklyNear, .reset5min, .reset30min: .yellow
        case .resetCompleted, .lowUsageResetSoon, .agentIdle: .green
        case .agentWaiting: .yellow
        }
    }

    /// Official Claude limits: register Buddy Island as Claude Code's status line (one click, with backup).
    private func connectClaudeCode() {
        do {
            try ClaudeStatusLine.install()
            islandVM.present(PeekContent(title: L("Connected to Claude Code"),
                                         message: L("Your limits will appear after Claude Code's next reply."),
                                         symbol: "checkmark.circle.fill", level: .green, duration: 7))
            Task { await model.refreshAll() }
        } catch {
            islandVM.present(PeekContent(title: L("Couldn't connect"), message: L("Claude Code settings couldn't be updated."),
                                         symbol: "exclamationmark.triangle.fill", level: .yellow, duration: 7))
        }
    }

    /// Offers the official connection once per launch when Claude accounts exist but it isn't set up.
    private func offerClaudeCodeConnectionIfNeeded() {
        guard !Demo.isEnabled, model.settings.claudeUsageSource == .statusLine, !ClaudeStatusLine.isInstalled(),
              model.accounts.contains(where: { $0.aiTool == .claude && $0.auth == .claudeCodeOAuth }) else { return }
        islandVM.present(PeekContent(title: L("Read your Claude limits"),
                                     message: L("Connect to Claude Code's status line — the official way, no token access."),
                                     symbol: "link", level: .green, duration: 14, action: .connectClaudeCode))
    }

    /// GitHub Releases: Bu announces new versions in the island; "Update" installs in place.
    private func setupUpdates() {
        guard !Demo.isEnabled else { return }
        let updates = model.updates
        updates.onAvailable = { [weak self] release in
            guard let self else { return }
            let now = Date()
            let s = self.model.settings
            switch UpdateNotice.decide(version: release.version, firstSeenVersion: s.updateFirstSeenVersion,
                                       firstSeenAt: s.updateFirstSeenAt, lastReminderAt: s.updateLastReminderAt, now: now) {
            case .announce:
                self.model.settings.updateFirstSeenVersion = release.version
                self.model.settings.updateFirstSeenAt = now
                self.islandVM.present(PeekContent(title: L("New version %@ available", release.tag),
                                                  message: L("Click to update Buddy Island. It restarts by itself."),
                                                  symbol: "arrow.down.circle.fill", level: .green, duration: 12,
                                                  action: .installUpdate))
            case .remind:
                // Available for 2+ days: Bu nudges again (at most once a day).
                self.model.settings.updateLastReminderAt = now
                let line = L("Boss, version %@ has been waiting for 2 days! Shall we update?", release.tag)
                self.director.celebrate(line)
                self.islandVM.present(PeekContent(title: L("Update pending"), message: line,
                                                  symbol: "arrow.down.circle.fill", level: .yellow, duration: 14,
                                                  action: .installUpdate))
            case .none:
                break
            }
        }
        islandVM.onAction = { [weak self] action in
            guard let self else { return }
            if action == .connectClaudeCode { self.connectClaudeCode(); return }
            guard action == .installUpdate, let release = self.model.updates.available else { return }
            self.islandVM.present(PeekContent(title: L("Updating…"), message: L("Downloading %@", release.tag),
                                              symbol: "arrow.down.circle", level: .green, duration: 30))
            Task { await self.model.updates.install(release) }
        }
        if model.settings.autoCheckUpdates {
            updates.startAutomaticChecks { [weak self] in self?.model.settings.skippedUpdateVersion }
        }
    }

    /// 🥚 First launch on Lucas's Mac (or `--easter-egg`): Bu celebrates a few times, then never again.
    private func runEasterEggIfNeeded() {
        let names = [NSFullUserName()] + model.discovered.map(\.displayName) + model.accounts.map(\.name)
        guard EasterEgg.forced || (!model.settings.easterEggShown && EasterEgg.isLucas(names)) else { return }
        if !EasterEgg.forced { model.settings.easterEggShown = true }
        DiagLog.write("easter egg 🥚")
        Task { @MainActor in
            for i in 0..<EasterEgg.repetitions {
                try? await Task.sleep(for: .seconds(i == 0 ? 2.5 : EasterEgg.interval))
                director.celebrate(EasterEgg.line)
                islandVM.present(PeekContent(title: nil, message: EasterEgg.line, symbol: "sparkles",
                                             level: .green, duration: 7))
            }
        }
    }

    static func migrateSync(_ db: Database) {
        let sem = DispatchSemaphore(value: 0)
        Task.detached { try? await db.migrate(); sem.signal() }
        sem.wait()
    }

    /// Opens the SQLite database; if it is corrupt, moves it aside and starts fresh (crash recovery).
    static func openDatabase() -> Database {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("BuddyIsland", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let path = dir.appendingPathComponent("buddyisland.sqlite").path
        do {
            let db = try Database(path: path)
            let sem = DispatchSemaphore(value: 0)
            nonisolated(unsafe) var migrationError: Error?
            Task.detached { do { try await db.migrate() } catch { migrationError = error }; sem.signal() }
            sem.wait()
            if let e = migrationError { throw e }
            return db
        } catch {
            Log.db.error("Database unusable (\(String(describing: error), privacy: .public)); recreating")
            let backup = path + ".corrupt-\(Int(Date().timeIntervalSince1970))"
            try? FileManager.default.moveItem(atPath: path, toPath: backup)
            let db = (try? Database(path: path)) ?? (try! Database.inMemory())
            let sem = DispatchSemaphore(value: 0)
            Task.detached { try? await db.migrate(); sem.signal() }
            sem.wait()
            return db
        }
    }

    // MARK: Debug snapshots (`--snapshot <dir>`): renders each island mode + Bu states to PNG.

    private func runSnapshots(to dir: String) async {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        island.suppressAutoCollapse = true
        try? await Task.sleep(for: .seconds(2))
        func shot(_ name: String) async {
            try? await Task.sleep(for: .seconds(1.2))
            guard let view = island.hostView else { return }
            Snapshot.write(view: view, to: "\(dir)/\(name).png", desktopBackground: Demo.isEnabled)
        }
        await shot("1-compact")
        // Frame-by-frame capture of the open/close animation.
        if let view = island.hostView {
            islandVM.expand()
            for i in 0..<12 {
                Snapshot.write(view: view, to: "\(dir)/anim-open-\(String(format: "%02d", i)).png")
                try? await Task.sleep(for: .milliseconds(70))
            }
            try? await Task.sleep(for: .seconds(0.6))
            islandVM.collapse()
            for i in 0..<8 {
                Snapshot.write(view: view, to: "\(dir)/anim-close-\(String(format: "%02d", i)).png")
                try? await Task.sleep(for: .milliseconds(70))
            }
        }
        islandVM.present(PeekContent(title: L("%@% of session used", "80"), message: L("Boss, we're getting close to the limit!"),
                                     symbol: AlertKind.usage80.symbol, level: .yellow, duration: 30))
        await shot("2-peek")
        islandVM.expand()
        await shot("3-expanded")
        islandVM.collapse()
        model.emitTestAlert(.agentIdle)
        await shot("3b-peek-agent")
        islandVM.collapse()
        islandVM.present(PeekContent(title: L("Open session"), message: L("Warp opened — the session is in the “test 1” tab. Click here so I can switch tabs for you."),
                                     symbol: "arrow.up.forward.app", level: .green, duration: 30, action: .openAccessibilitySettings))
        await shot("3c-peek-ax")
        islandVM.collapse(); islandVM.collapse()
        await shot("3d-compact-after-alert")
        // Illustrative MacBook-top images for the README / social posts.
        islandVM.collapse(); islandVM.collapse()
        try? await Task.sleep(for: .seconds(1.6))
        if let v = island.hostView {
            Snapshot.writeHero(view: v, geometry: islandVM.geometry, height: 190, to: "\(dir)/hero-compact.png")
        }
        islandVM.expand()
        director.preview(.working)
        try? await Task.sleep(for: .seconds(1.8))
        if let v = island.hostView {
            Snapshot.writeHero(view: v, geometry: islandVM.geometry,
                               height: islandVM.geometry.size(for: .expanded).height + 70, to: "\(dir)/hero-expanded.png")
        }
        islandVM.collapse()
        islandVM.expand()
        for s in [MascotState.working, .sleeping, .panic, .happy] {
            director.preview(s)
            await shot("4-expanded-\(s.rawValue)")
        }
        islandVM.collapse(); islandVM.collapse()
        showDashboard(page: .dashboard)
        try? await Task.sleep(for: .seconds(2))
        if let v = dashboardWindow?.contentView { Snapshot.write(view: v, to: "\(dir)/5-dashboard.png") }
        for (p, n) in [(DashboardPage.accounts, "6-accounts"), (.history, "7-history"), (.mascot, "8-mascot"), (.settings, "9-settings"), (.sessions, "10-sessions")] {
            dashboardNav.page = p
            try? await Task.sleep(for: .seconds(1.5))
            if let v = dashboardWindow?.contentView { Snapshot.write(view: v, to: "\(dir)/\(n).png") }
        }
        NSApp.terminate(nil)
    }

    // MARK: Status item

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        updateStatusIcon()
        buildStatusMenu()
    }

    private func buildStatusMenu() {
        let menu = NSMenu()
        menu.addItem(withTitle: L("Expand island"), action: #selector(toggleIsland), keyEquivalent: "e").target = self
        menu.addItem(withTitle: L("Open dashboard"), action: #selector(openDashboardAction), keyEquivalent: "d").target = self
        menu.addItem(withTitle: L("Refresh now"), action: #selector(refreshAction), keyEquivalent: "r").target = self
        menu.addItem(withTitle: L("Check for updates…"), action: #selector(checkUpdatesAction), keyEquivalent: "u").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: L("Mute/unmute Bu"), action: #selector(toggleMute), keyEquivalent: "m").target = self
        menu.addItem(withTitle: L("Settings…"), action: #selector(openSettings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: L("Quit Buddy Island"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu
    }

    private func updateStatusIcon() {
        guard let button = statusItem?.button else { return }
        let symbol: String
        switch model?.primaryLevel ?? .unavailable {
        case .sleeping: symbol = "moon.zzz.fill"
        case .red: symbol = "exclamationmark.circle.fill"
        default: symbol = "sparkle"
        }
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Buddy Island")
        button.toolTip = "Buddy Island — \(model?.primaryLevel.displayName ?? "")"
    }

    @objc private func toggleIsland() { islandVM.toggle() }
    @objc private func openDashboardAction() { showDashboard() }
    @objc private func openSettings() { showDashboard(page: .settings) }
    @objc private func checkUpdatesAction() {
        Task {
            await model.updates.check(manual: true)
            switch model.updates.state {
            case .available: break   // onAvailable shows it in the island
            case .upToDate:
                islandVM.present(PeekContent(title: L("Updates"), message: L("You're up to date."),
                                             symbol: "checkmark.circle.fill", level: .green, duration: 5))
            case .failed(let m):
                islandVM.present(PeekContent(title: L("Updates"), message: m, symbol: "exclamationmark.triangle.fill",
                                             level: .yellow, duration: 6))
            default: break
            }
        }
    }

    @objc private func refreshAction() { Task { await model.refreshAll() } }
    @objc private func toggleMute() { model.settings.mascot.muted.toggle() }

    // MARK: Dashboard

    func showDashboard(page: DashboardPage? = nil) {
        if let page { dashboardNav.page = page }
        islandVM.collapse()
        if dashboardWindow == nil {
            let (model, director, nav) = (self.model!, self.director!, dashboardNav)
            let root = LanguageRoot(model: model) { DashboardView(model: model, director: director, nav: nav) }
            let w = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1040, height: 700),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.title = "Buddy Island"
            w.titlebarAppearsTransparent = true
            w.isReleasedWhenClosed = false
            w.appearance = NSAppearance(named: .darkAqua)
            w.contentViewController = NSHostingController(rootView: root)
            w.setContentSize(CGSize(width: 1040, height: 700))
            w.center()
            w.setFrameAutosaveName("BuddyIslandDashboard")
            dashboardWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        dashboardWindow?.makeKeyAndOrderFront(nil)
    }
}

final class DebugPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}
