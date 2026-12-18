import AppKit
import SwiftUI

struct AccountsPage: View {
    var model: AppModel
    @State private var editing: Account?
    @State private var adding = false
    @State private var confirmDelete: Account?
    @State private var launchError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                SectionHeader(L("Saved accounts"))
                Spacer()
                Button { adding = true } label: { Label(L("Add account"), systemImage: "plus") }
            }
            if model.accounts.isEmpty {
                GlassCard { Text(L("No accounts yet. Use the detection below or add one manually.")).foregroundStyle(.secondary) }
            }
            VStack(spacing: 8) {
                ForEach(model.accounts) { a in accountRow(a) }
            }

            HStack {
                SectionHeader(L("Detected on this Mac (read-only)"))
                Spacer()
                Button { Task { await model.rediscover() } } label: { Label(L("Detect again"), systemImage: "magnifyingglass") }
            }
            GlassCard {
                VStack(alignment: .leading, spacing: 10) {
                    if model.discovered.isEmpty && model.discoveredTokenFiles.isEmpty {
                        Text(L("No Claude Code configuration found.")).foregroundStyle(.secondary)
                    }
                    ForEach(model.discovered, id: \.configDir) { c in
                        HStack(spacing: 10) {
                            Image(systemName: "folder").foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(c.email ?? c.displayName ?? L("Not signed in")).font(.callout.weight(.medium))
                                Text("\(c.configDir) · \(c.kind.displayName) · \(c.hasKeychainItem ? "Keychain" : c.hasCredentialsFile ? ".credentials.json" : L("no credential"))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if model.isImported(c) { Text(L("Added")).font(.caption).foregroundStyle(.secondary) }
                            else { Button(L("Add")) { Task { await model.importDiscovered(c) } }.disabled(!c.hasCredential) }
                        }
                    }
                    ForEach(model.discoveredTokenFiles, id: \.path) { t in
                        HStack(spacing: 10) {
                            Image(systemName: "key").foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("claude-\(t.name)").font(.callout.weight(.medium))
                                Text(t.path).font(.caption).foregroundStyle(.secondary)
                                if !t.permissionsOK {
                                    Text(L("⚠︎ Permissions too open — run chmod 600 on this file.")).font(.caption).foregroundStyle(.orange)
                                }
                            }
                            Spacer()
                            if model.isImported(t) { Text(L("Added")).font(.caption).foregroundStyle(.secondary) }
                            else { Button(L("Add")) { Task { await model.importTokenFile(t) } } }
                        }
                    }
                    Divider()
                    Text(LocalizedStringKey(L("Claude Island reads %@, directories set by CLAUDE_CONFIG_DIR, %@, and %@. Nothing is modified. Tokens are never copied or logged.", "`~/.claude.json`", "`~/.claude-*`", "`~/.config/claude/*.token`")))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .sheet(isPresented: $adding) { AccountEditor(model: model, account: nil) }
        .sheet(item: $editing) { a in AccountEditor(model: model, account: a) }
        .alert(L("Remove account?"), isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } })) {
            Button(L("Remove"), role: .destructive) { if let a = confirmDelete { Task { await model.remove(a) } } }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text(L("The account is removed from Claude Island. Claude Code files and login are not affected."))
        }
        .alert(L("Couldn't open Claude"), isPresented: Binding(get: { launchError != nil }, set: { if !$0 { launchError = nil } })) {
            Button("OK") {}
        } message: { Text(launchError ?? "") }
    }

    private func accountRow(_ a: Account) -> some View {
        let st = model.state(for: a)
        return GlassCard(padding: 12) {
            HStack(spacing: 12) {
                LevelDot(color: Theme.color(st.status))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(a.name).font(.headline)
                        if a.isPrimary { Pill(text: L("Primary"), color: Theme.clawd.opacity(0.35)) }
                        Pill(text: a.kind.displayName)
                    }
                    Text([a.email, a.auth.displayName, st.status.displayName].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary)
                    if let e = st.lastError { Text(e).font(.caption).foregroundStyle(.orange).lineLimit(2) }
                }
                Spacer()
                Toggle(L("Monitor"), isOn: Binding(get: { a.isMonitored }, set: { v in Task { await model.setMonitored(a, v) } }))
                    .toggleStyle(.switch).labelsHidden().help(L("Turn monitoring on/off"))
                Menu {
                    Button(L("Edit…")) { editing = a }
                    Button(L("Set as primary")) { Task { await model.setPrimary(a) } }.disabled(a.isPrimary)
                    Button(L("Refresh now")) { Task { await model.refresh(a, force: true) } }
                    if ClaudeLauncher.canLaunch(a) {
                        Button(L("Open Claude Code in this account")) {
                            do { try ClaudeLauncher.launch(a) } catch { launchError = error.localizedDescription }
                        }
                    }
                    Divider()
                    Button(L("Remove…"), role: .destructive) { confirmDelete = a }
                } label: { Image(systemName: "ellipsis.circle") }
                .menuStyle(.borderlessButton).fixedSize()
            }
        }
    }
}

struct AccountEditor: View {
    var model: AppModel
    var account: Account?
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var email = ""
    @State private var kind: AccountKind = .pro
    @State private var auth: AuthMethod = .claudeCodeOAuth
    @State private var configDir = ""
    @State private var tokenFile = ""
    @State private var apiKey = ""
    @State private var monitored = true

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(account == nil ? L("New account") : L("Edit account")).font(.title2.weight(.semibold))
            Form {
                TextField(L("Name"), text: $name)
                TextField(L("Email (optional)"), text: $email)
                Picker(L("Type"), selection: $kind) { ForEach(AccountKind.allCases, id: \.self) { Text($0.displayName).tag($0) } }
                Picker(L("Authentication"), selection: $auth) {
                    Text(AuthMethod.claudeCodeOAuth.displayName).tag(AuthMethod.claudeCodeOAuth)
                    Text(AuthMethod.tokenFile.displayName).tag(AuthMethod.tokenFile)
                    Text(AuthMethod.adminAPIKey.displayName).tag(AuthMethod.adminAPIKey)
                    Text(AuthMethod.none.displayName).tag(AuthMethod.none)
                }
                switch auth {
                case .claudeCodeOAuth:
                    HStack {
                        TextField(L("Configuration directory"), text: $configDir, prompt: Text("~/.claude"))
                        Button(L("Choose…")) { pick(directory: true) { configDir = $0 } }
                    }
                    Text(L("Uses the login Claude Code stored in the Keychain for this directory. Read-only."))
                        .font(.caption).foregroundStyle(.secondary)
                case .tokenFile:
                    HStack {
                        TextField(L(".token file"), text: $tokenFile, prompt: Text("~/.config/claude/account.token"))
                        Button(L("Choose…")) { pick(directory: false) { tokenFile = $0 } }
                    }
                    Text(LocalizedStringKey(L("Token generated by `claude setup-token`. Only the path is saved, used to open Claude Code in this account. Its limits can't be read within Anthropic's terms.")))
                        .font(.caption).foregroundStyle(.secondary)
                case .adminAPIKey:
                    SecureField(account == nil ? L("Admin API key (sk-ant-admin…)") : L("New Admin API key (leave empty to keep)"), text: $apiKey)
                    Text(L("Stored in the macOS Keychain. Shows the organization's tokens and cost via the Usage & Cost Analytics API."))
                        .font(.caption).foregroundStyle(.secondary)
                case .localFiles:
                    Text(L("Usage is read from the tool's own local files (e.g. Codex sessions). No credentials needed."))
                        .font(.caption).foregroundStyle(.secondary)
                case .none:
                    Text(L("No credential: the account shows as unavailable.")).font(.caption).foregroundStyle(.secondary)
                }
                Toggle(L("Monitor this account"), isOn: $monitored)
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button(L("Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(account == nil ? L("Add") : L("Save")) { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || (auth == .adminAPIKey && account == nil && apiKey.isEmpty))
            }
        }
        .padding(20)
        .frame(width: 520)
        .onAppear(perform: load)
    }

    private func load() {
        guard let a = account else { return }
        name = a.name; email = a.email ?? ""; kind = a.kind; auth = a.auth
        configDir = a.configDir ?? ""; tokenFile = a.tokenFile ?? ""; monitored = a.isMonitored
    }

    private func expand(_ p: String) -> String {
        let t = p.trimmingCharacters(in: .whitespaces)
        return t.hasPrefix("~") ? FileManager.default.homeDirectoryForCurrentUser.path + t.dropFirst() : t
    }

    private func save() {
        var a = account ?? Account(name: name)
        a.name = name.trimmingCharacters(in: .whitespaces)
        a.email = email.isEmpty ? nil : email
        a.kind = auth == .adminAPIKey ? .api : kind
        a.auth = auth
        a.isMonitored = monitored
        a.tokenFile = auth == .tokenFile ? expand(tokenFile) : nil
        if auth == .claudeCodeOAuth {
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            let dir = configDir.isEmpty ? home + "/.claude" : expand(configDir)
            a.configDir = dir
            a.keychainService = ClaudeCodeCredentialReader.keychainService(forConfigDir: dir, isDefault: dir == home + "/.claude")
        }
        let key = apiKey
        Task {
            if account == nil { await model.add(a, apiKey: key) } else { await model.update(a, apiKey: key) }
        }
        dismiss()
    }

    private func pick(directory: Bool, _ done: @escaping (String) -> Void) {
        let p = NSOpenPanel()
        p.canChooseDirectories = directory
        p.canChooseFiles = !directory
        p.showsHiddenFiles = true
        p.directoryURL = FileManager.default.homeDirectoryForCurrentUser
        if p.runModal() == .OK, let u = p.url { done(u.path) }
    }
}
