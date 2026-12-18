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
                SectionHeader("Contas cadastradas")
                Spacer()
                Button { adding = true } label: { Label("Adicionar conta", systemImage: "plus") }
            }
            if model.accounts.isEmpty {
                GlassCard { Text("Nenhuma conta ainda. Use a detecção abaixo ou adicione manualmente.").foregroundStyle(.secondary) }
            }
            VStack(spacing: 8) {
                ForEach(model.accounts) { a in accountRow(a) }
            }

            HStack {
                SectionHeader("Detectadas neste Mac (somente leitura)")
                Spacer()
                Button { Task { await model.rediscover() } } label: { Label("Detectar novamente", systemImage: "magnifyingglass") }
            }
            GlassCard {
                VStack(alignment: .leading, spacing: 10) {
                    if model.discovered.isEmpty && model.discoveredTokenFiles.isEmpty {
                        Text("Nenhuma configuração do Claude Code encontrada.").foregroundStyle(.secondary)
                    }
                    ForEach(model.discovered, id: \.configDir) { c in
                        HStack(spacing: 10) {
                            Image(systemName: "folder").foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(c.email ?? c.displayName ?? "Sem login").font(.callout.weight(.medium))
                                Text("\(c.configDir) · \(c.kind.displayName) · \(c.hasKeychainItem ? "Keychain" : c.hasCredentialsFile ? ".credentials.json" : "sem credencial")")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if model.isImported(c) { Text("Adicionada").font(.caption).foregroundStyle(.secondary) }
                            else { Button("Adicionar") { Task { await model.importDiscovered(c) } }.disabled(!c.hasCredential) }
                        }
                    }
                    ForEach(model.discoveredTokenFiles, id: \.path) { t in
                        HStack(spacing: 10) {
                            Image(systemName: "key").foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("claude-\(t.name)").font(.callout.weight(.medium))
                                Text(t.path).font(.caption).foregroundStyle(.secondary)
                                if !t.permissionsOK {
                                    Text("⚠︎ Permissões abertas demais — rode chmod 600 neste arquivo.").font(.caption).foregroundStyle(.orange)
                                }
                            }
                            Spacer()
                            if model.isImported(t) { Text("Adicionada").font(.caption).foregroundStyle(.secondary) }
                            else { Button("Adicionar") { Task { await model.importTokenFile(t) } } }
                        }
                    }
                    Divider()
                    Text("Claude Island lê \(Text("~/.claude.json").font(.caption.monospaced())), diretórios definidos por CLAUDE_CONFIG_DIR, \(Text("~/.claude-*").font(.caption.monospaced())) e \(Text("~/.config/claude/*.token").font(.caption.monospaced())). Nada é alterado. Tokens nunca são copiados nem registrados em log.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .sheet(isPresented: $adding) { AccountEditor(model: model, account: nil) }
        .sheet(item: $editing) { a in AccountEditor(model: model, account: a) }
        .alert("Remover conta?", isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } })) {
            Button("Remover", role: .destructive) { if let a = confirmDelete { Task { await model.remove(a) } } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("A conta sai do Claude Island. Arquivos e login do Claude Code não são afetados.")
        }
        .alert("Não foi possível abrir o Claude", isPresented: Binding(get: { launchError != nil }, set: { if !$0 { launchError = nil } })) {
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
                        if a.isPrimary { Pill(text: "Principal", color: Theme.clawd.opacity(0.35)) }
                        Pill(text: a.kind.displayName)
                    }
                    Text([a.email, a.auth.displayName, st.status.displayName].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary)
                    if let e = st.lastError { Text(e).font(.caption).foregroundStyle(.orange).lineLimit(2) }
                }
                Spacer()
                Toggle("Monitorar", isOn: Binding(get: { a.isMonitored }, set: { v in Task { await model.setMonitored(a, v) } }))
                    .toggleStyle(.switch).labelsHidden().help("Ativar/desativar monitoramento")
                Menu {
                    Button("Editar…") { editing = a }
                    Button("Definir como principal") { Task { await model.setPrimary(a) } }.disabled(a.isPrimary)
                    Button("Atualizar agora") { Task { await model.refresh(a, force: true) } }
                    if ClaudeLauncher.canLaunch(a) {
                        Button("Abrir Claude Code nesta conta") {
                            do { try ClaudeLauncher.launch(a) } catch { launchError = error.localizedDescription }
                        }
                    }
                    Divider()
                    Button("Remover…", role: .destructive) { confirmDelete = a }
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
            Text(account == nil ? "Nova conta" : "Editar conta").font(.title2.weight(.semibold))
            Form {
                TextField("Nome", text: $name)
                TextField("E-mail (opcional)", text: $email)
                Picker("Tipo", selection: $kind) { ForEach(AccountKind.allCases, id: \.self) { Text($0.displayName).tag($0) } }
                Picker("Autenticação", selection: $auth) {
                    Text(AuthMethod.claudeCodeOAuth.displayName).tag(AuthMethod.claudeCodeOAuth)
                    Text(AuthMethod.tokenFile.displayName).tag(AuthMethod.tokenFile)
                    Text(AuthMethod.adminAPIKey.displayName).tag(AuthMethod.adminAPIKey)
                    Text(AuthMethod.none.displayName).tag(AuthMethod.none)
                }
                switch auth {
                case .claudeCodeOAuth:
                    HStack {
                        TextField("Diretório de configuração", text: $configDir, prompt: Text("~/.claude"))
                        Button("Escolher…") { pick(directory: true) { configDir = $0 } }
                    }
                    Text("Usa o login que o Claude Code guardou no Keychain para esse diretório. Somente leitura.")
                        .font(.caption).foregroundStyle(.secondary)
                case .tokenFile:
                    HStack {
                        TextField("Arquivo .token", text: $tokenFile, prompt: Text("~/.config/claude/conta.token"))
                        Button("Escolher…") { pick(directory: false) { tokenFile = $0 } }
                    }
                    Text("Token gerado por `claude setup-token`. Só o caminho é salvo; o uso é lido dos headers de rate limit (1 chamada mínima ao Haiku por consulta).")
                        .font(.caption).foregroundStyle(.secondary)
                case .adminAPIKey:
                    SecureField(account == nil ? "Admin API key (sk-ant-admin…)" : "Nova Admin API key (deixe vazio para manter)", text: $apiKey)
                    Text("Guardada no Keychain do macOS. Mostra tokens e custo da organização via Usage & Cost Analytics API.")
                        .font(.caption).foregroundStyle(.secondary)
                case .none:
                    Text("Sem credencial: a conta aparece como indisponível.").font(.caption).foregroundStyle(.secondary)
                }
                Toggle("Monitorar esta conta", isOn: $monitored)
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("Cancelar") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(account == nil ? "Adicionar" : "Salvar") { save() }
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
