import SwiftUI

struct SettingsPage: View {
    @Bindable var model: AppModel
    @State private var launchError: String?
    @State private var newDir = ""

    var body: some View {
        Form {
            ClaudeUsageSection(model: model)
            UpdatesSection(model: model)
            Section(L("Language")) {
                Picker(L("Language"), selection: $model.settings.language) {
                    ForEach(AppLanguage.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
            }
            Section(L("Appearance & island")) {
                Picker(L("Screen"), selection: $model.settings.screen) {
                    ForEach(ScreenPreference.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
                Toggle(L("Show % in compact mode"), isOn: $model.settings.showPercentInCompact)
                Picker(L("Percentage shown"), selection: $model.settings.compactShowsRemaining) {
                    Text(L("Used (same as Claude's /usage)")).tag(false)
                    Text(L("Remaining")).tag(true)
                }
                Toggle(L("Expand on hover"), isOn: $model.settings.expandOnHover)
                Toggle(L("Hide in full-screen apps"), isOn: $model.settings.hideWhenFullscreen)
            }
            Section(L("System")) {
                Toggle(L("Open at login"), isOn: Binding(
                    get: { model.settings.launchAtLogin },
                    set: { v in
                        launchError = LaunchAtLogin.set(v)
                        model.settings.launchAtLogin = launchError == nil ? v : LaunchAtLogin.isEnabled
                    }))
                if let e = launchError { Text(e).font(.caption).foregroundStyle(.orange) }
                Picker(L("Refresh usage every"), selection: $model.settings.pollInterval) {
                    Text(L("1 minute")).tag(TimeInterval(60))
                    Text(L("%@ minutes", "2")).tag(TimeInterval(120))
                    Text(L("%@ minutes", "3")).tag(TimeInterval(180))
                    Text(L("%@ minutes", "5")).tag(TimeInterval(300))
                    Text(L("%@ minutes", "10")).tag(TimeInterval(600))
                }
            }
            Section {
                LabeledContent(L("Green above")) {
                    Slider(value: $model.settings.thresholds.greenAbove, in: 0.3...0.9, step: 0.05)
                    Text(L("%@% remaining", "\(Int(model.settings.thresholds.greenAbove * 100))")).monospacedDigit().frame(width: 110, alignment: .trailing)
                }
                LabeledContent(L("Red below")) {
                    Slider(value: $model.settings.thresholds.redBelow, in: 0.05...0.4, step: 0.05)
                    Text(L("%@% remaining", "\(Int(model.settings.thresholds.redBelow * 100))")).monospacedDigit().frame(width: 110, alignment: .trailing)
                }
                HStack(spacing: 14) {
                    legend(.green, "> \(Int(model.settings.thresholds.greenAbove * 100))%")
                    legend(.yellow, "\(Int(model.settings.thresholds.redBelow * 100))–\(Int(model.settings.thresholds.greenAbove * 100))%")
                    legend(.red, "< \(Int(model.settings.thresholds.redBelow * 100))%")
                    legend(.sleeping, L("limit reached"))
                }
                .font(.caption)
            } header: { Text(L("Indicator thresholds")) }
            Section(L("Notifications")) {
                Toggle(L("Show alerts on the island"), isOn: $model.settings.islandNotifications)
                Toggle(L("Native macOS notifications"), isOn: $model.settings.nativeNotifications)
                ForEach(AlertKind.allCases, id: \.self) { kind in
                    HStack {
                        Toggle(kind.displayName, isOn: Binding(
                            get: { !model.settings.disabledAlerts.contains(kind) },
                            set: { on in if on { model.settings.disabledAlerts.remove(kind) } else { model.settings.disabledAlerts.insert(kind) } }))
                        Spacer()
                        Button(L("Test")) { model.emitTestAlert(kind) }.controlSize(.small)
                    }
                }
            }
            Section(L("Claude Code agents")) {
                Picker(L("Remind about waiting agent after"), selection: Binding(
                    get: { model.settings.agentReminderMinutes },
                    set: { model.settings.agentReminderMinutes = $0 })) {
                    Text(L("Never")).tag([Int]())
                    Text(L("%@ and %@ min", "2", "10")).tag([2, 10])
                    Text(L("%@ and %@ min", "5", "15")).tag([5, 15])
                    Text(L("%@ and %@ min", "10", "30")).tag([10, 30])
                }
                LabeledContent(L("Switch to the session's tab")) {
                    if AXTabFocuser.isTrusted {
                        Label(L("Accessibility allowed"), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        Button(L("Open Accessibility settings…")) { AXTabFocuser.openSettings() }
                    }
                }
                Text(L("Terminal and iTerm switch tabs via AppleScript. Warp, Ghostty and editors need the Accessibility permission for Claude Island to select the right tab."))
                    .font(.caption).foregroundStyle(.secondary)
                Text(L("The “Agent finished” alert appears when an agent goes from working to idle. Titles come from the title Claude Code generates for each session."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section(L("Extra Claude Code directories")) {
                ForEach(model.settings.extraConfigDirs, id: \.self) { d in
                    HStack {
                        Text(d).font(.callout.monospaced())
                        Spacer()
                        Button(role: .destructive) { model.settings.extraConfigDirs.removeAll { $0 == d } } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                    }
                }
                HStack {
                    TextField(L("Path (e.g. ~/.claude-work)"), text: $newDir)
                    Button(L("Add")) {
                        let d = newDir.trimmingCharacters(in: .whitespaces)
                        guard !d.isEmpty, !model.settings.extraConfigDirs.contains(d) else { return }
                        model.settings.extraConfigDirs.append(d)
                        newDir = ""
                        Task { await model.rediscover() }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
    }

    private func legend(_ l: UsageLevel, _ t: String) -> some View {
        HStack(spacing: 4) { LevelDot(color: Theme.color(l), size: 6); Text(t).foregroundStyle(.secondary) }
    }
}

struct MascotSettingsPage: View {
    @Bindable var model: AppModel
    var director: ClawdDirector
    @State private var previewState: ClawdState = .idle
    /// Separate scene: an SKScene can only be presented in one view, and the island owns the main one.
    @State private var previewScene = ClawdScene(size: CGSize(width: 200, height: 100))

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            GlassCard {
                HStack(alignment: .center, spacing: 18) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.black)
                        ClawdStageView(scene: previewScene).padding(8)
                    }
                    .frame(width: 220, height: 120)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Clawd").font(.title2.weight(.semibold))
                        Text(L("Current state: %@", director.state.rawValue)).font(.callout).foregroundStyle(.secondary)
                        if let b = director.bubble { Text("“\(b.text)”").font(.callout.italic()) }
                        HStack {
                            Picker(L("Animation"), selection: $previewState) {
                                ForEach(ClawdState.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                            }
                            .frame(width: 200)
                            Button(L("Show")) { director.preview(previewState) }
                        }
                        Button(L("Make Clawd talk")) { director.sayPreview() }
                    }
                }
            }
            .onAppear { previewScene.setTool(model.activeTool); previewScene.apply(director.state, force: true) }
            .onChange(of: director.state) { _, s in previewScene.apply(s) }
            .onChange(of: model.activeTool) { _, t in previewScene.setTool(t) }
            Form {
                Section(L("Behavior")) {
                    Toggle(L("Show Clawd"), isOn: $model.settings.mascot.enabled)
                    Toggle(L("Walk around the island"), isOn: $model.settings.mascot.walks)
                    Toggle(L("Jump"), isOn: $model.settings.mascot.jumps)
                }
                Section(L("Speech")) {
                    Toggle(L("Mute Clawd"), isOn: $model.settings.mascot.muted)
                    Picker(L("Comment frequency"), selection: $model.settings.mascot.frequency) {
                        ForEach(SpeechFrequency.allCases, id: \.self) { Text($0.displayName).tag($0) }
                    }
                    Picker(L("Character"), selection: Binding(
                        get: { model.settings.mascot.character ?? .automatic },
                        set: { model.settings.mascot.character = $0 == .automatic ? nil : $0 })) {
                        Text(L("Automatic (follows the AI you're using)")).tag(MascotCharacter.automatic)
                        ForEach(AITool.allCases, id: \.self) { t in
                            Text("\(t.mascotName) — \(t.displayName)").tag(MascotCharacter(rawValue: t.rawValue)!)
                        }
                    }
                    Picker(L("Personality"), selection: $model.settings.mascot.personality) {
                        ForEach(PersonalityStyle.allCases, id: \.self) { Text($0.displayName).tag($0) }
                    }
                    Toggle(L("Show speech in compact mode"), isOn: $model.settings.mascot.showBubbleInCompact)
                    Text(L("Important alerts always appear; frequency only controls spontaneous comments. %@ lines available.", "\(PhraseBook.totalLineCount)"))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
        }
    }
}

/// Settings → Updates: current version, check now, install, skip, automatic checks.
struct UpdatesSection: View {
    @Bindable var model: AppModel

    var body: some View {
        let updates = model.updates
        Section(L("Updates")) {
            LabeledContent(L("Current version"), value: AppInfo.version)
            Toggle(L("Check for updates automatically"), isOn: $model.settings.autoCheckUpdates)
            HStack {
                switch updates.state {
                case .checking: ProgressView().controlSize(.small); Text(L("Checking…"))
                case .upToDate: Label(L("You're up to date."), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                case .available(let r): Label(L("Version %@ is available.", r.tag), systemImage: "arrow.down.circle.fill").foregroundStyle(.green)
                case .downloading: ProgressView().controlSize(.small); Text(L("Downloading…"))
                case .installing: ProgressView().controlSize(.small); Text(L("Installing…"))
                case .failed(let m): Text(m).foregroundStyle(.orange)
                case .idle: Text(updates.lastChecked.map { L("Last checked %@", $0.relativeDescription) } ?? L("Not checked yet"))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if let r = updates.available {
                    Button(L("Skip this version")) { model.settings.skippedUpdateVersion = r.version; Task { await updates.check(manual: false, skipped: r.version) } }
                    Button(L("Release notes")) { NSWorkspace.shared.open(r.page) }
                    Button(AppInfo.canSelfUpdate ? L("Install and restart") : L("Download")) { Task { await updates.install(r) } }
                        .buttonStyle(.borderedProminent)
                } else {
                    Button(L("Check now")) { Task { await updates.check(manual: true) } }
                        .disabled(updates.state == .checking)
                }
            }
            Text(L("Updates come from GitHub Releases. Downloads are verified (SHA-256 and code signature) before replacing the app."))
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// Settings → Claude usage: official status-line connection (default) or opt-in login token.
struct ClaudeUsageSection: View {
    @Bindable var model: AppModel
    @State private var connected = ClaudeStatusLine.isInstalled()
    @State private var confirmToken = false
    @State private var error: String?

    var body: some View {
        Section(L("Claude usage")) {
            Picker(L("Source"), selection: Binding(
                get: { model.settings.claudeUsageSource },
                set: { v in if v == .loginToken { confirmToken = true } else { model.settings.claudeUsageSource = v } })) {
                Text(L("Claude Code status line (official)")).tag(ClaudeUsageSource.statusLine)
                Text(L("Claude Code login token (unofficial)")).tag(ClaudeUsageSource.loginToken)
            }
            if model.settings.claudeUsageSource == .statusLine {
                HStack {
                    Label(connected ? L("Connected to Claude Code") : L("Not connected"),
                          systemImage: connected ? "checkmark.circle.fill" : "link")
                        .foregroundStyle(connected ? .green : .secondary)
                    Spacer()
                    Button(connected ? L("Disconnect") : L("Connect to Claude Code")) {
                        do {
                            if connected { try ClaudeStatusLine.uninstall() } else { try ClaudeStatusLine.install() }
                            connected = ClaudeStatusLine.isInstalled(); error = nil
                            Task { await model.refreshAll() }
                        } catch { self.error = L("Claude Code settings couldn't be updated.") }
                    }
                }
                Text(L("Claude Code sends your 5-hour and weekly limits to its status line; Claude Island reads them from there and never touches your login. Limits update while Claude Code is open. Your settings are backed up and any existing status line keeps working."))
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text(L("Reads Claude Code's login token to call an undocumented usage endpoint. Anthropic's terms reserve subscription credentials for its own apps, so this may break their terms and can stop working at any time."))
                    .font(.caption).foregroundStyle(.orange)
            }
            if let error { Text(error).font(.caption).foregroundStyle(.orange) }
        }
        .alert(L("Use your Claude Code login token?"), isPresented: $confirmToken) {
            Button(L("Use it anyway"), role: .destructive) { model.settings.claudeUsageSource = .loginToken; Task { await model.refreshAll() } }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text(L("This reads the OAuth token Claude Code stored on your Mac to check usage. Anthropic says subscription credentials are only for its own apps, so this may break their terms. Use at your own risk."))
        }
    }
}
