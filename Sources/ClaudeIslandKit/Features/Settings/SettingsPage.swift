import SwiftUI

struct SettingsPage: View {
    @Bindable var model: AppModel
    @State private var launchError: String?
    @State private var newDir = ""

    var body: some View {
        Form {
            Section("Aparência e ilha") {
                Picker("Tela", selection: $model.settings.screen) {
                    ForEach(ScreenPreference.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
                Toggle("Mostrar % no modo compacto", isOn: $model.settings.showPercentInCompact)
                Picker("Percentual exibido", selection: $model.settings.compactShowsRemaining) {
                    Text("Usado (igual ao /usage do Claude)").tag(false)
                    Text("Restante").tag(true)
                }
                Toggle("Expandir ao passar o mouse", isOn: $model.settings.expandOnHover)
                Toggle("Ocultar em apps em tela cheia", isOn: $model.settings.hideWhenFullscreen)
            }
            Section("Sistema") {
                Toggle("Abrir ao iniciar sessão", isOn: Binding(
                    get: { model.settings.launchAtLogin },
                    set: { v in
                        launchError = LaunchAtLogin.set(v)
                        model.settings.launchAtLogin = launchError == nil ? v : LaunchAtLogin.isEnabled
                    }))
                if let e = launchError { Text(e).font(.caption).foregroundStyle(.orange) }
                Picker("Atualizar uso a cada", selection: $model.settings.pollInterval) {
                    Text("1 minuto").tag(TimeInterval(60))
                    Text("2 minutos").tag(TimeInterval(120))
                    Text("3 minutos").tag(TimeInterval(180))
                    Text("5 minutos").tag(TimeInterval(300))
                    Text("10 minutos").tag(TimeInterval(600))
                }
            }
            Section {
                LabeledContent("Verde acima de") {
                    Slider(value: $model.settings.thresholds.greenAbove, in: 0.3...0.9, step: 0.05)
                    Text("\(Int(model.settings.thresholds.greenAbove * 100))% restante").monospacedDigit().frame(width: 110, alignment: .trailing)
                }
                LabeledContent("Vermelho abaixo de") {
                    Slider(value: $model.settings.thresholds.redBelow, in: 0.05...0.4, step: 0.05)
                    Text("\(Int(model.settings.thresholds.redBelow * 100))% restante").monospacedDigit().frame(width: 110, alignment: .trailing)
                }
                HStack(spacing: 14) {
                    legend(.green, "> \(Int(model.settings.thresholds.greenAbove * 100))%")
                    legend(.yellow, "\(Int(model.settings.thresholds.redBelow * 100))–\(Int(model.settings.thresholds.greenAbove * 100))%")
                    legend(.red, "< \(Int(model.settings.thresholds.redBelow * 100))%")
                    legend(.sleeping, "limite atingido")
                }
                .font(.caption)
            } header: { Text("Limites dos indicadores") }
            Section("Notificações") {
                Toggle("Mostrar alertas na ilha", isOn: $model.settings.islandNotifications)
                Toggle("Notificações nativas do macOS", isOn: $model.settings.nativeNotifications)
                ForEach(AlertKind.allCases, id: \.self) { kind in
                    HStack {
                        Toggle(kind.displayName, isOn: Binding(
                            get: { !model.settings.disabledAlerts.contains(kind) },
                            set: { on in if on { model.settings.disabledAlerts.remove(kind) } else { model.settings.disabledAlerts.insert(kind) } }))
                        Spacer()
                        Button("Testar") { model.emitTestAlert(kind) }.controlSize(.small)
                    }
                }
            }
            Section("Agentes do Claude Code") {
                Picker("Lembrar agente esperando após", selection: Binding(
                    get: { model.settings.agentReminderMinutes },
                    set: { model.settings.agentReminderMinutes = $0 })) {
                    Text("Nunca").tag([Int]())
                    Text("2 e 10 min").tag([2, 10])
                    Text("5 e 15 min").tag([5, 15])
                    Text("10 e 30 min").tag([10, 30])
                }
                LabeledContent("Trocar para a aba da sessão") {
                    if AXTabFocuser.isTrusted {
                        Label("Acessibilidade permitida", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        Button("Abrir ajustes de Acessibilidade…") { AXTabFocuser.openSettings() }
                    }
                }
                Text("Terminal e iTerm trocam de aba via AppleScript. Warp, Ghostty e editores precisam da permissão de Acessibilidade para o Claude Island selecionar a aba certa.")
                    .font(.caption).foregroundStyle(.secondary)
                Text("O alerta “Agente terminou” aparece quando um agente passa de trabalhando para ocioso. Os títulos vêm do título gerado pelo Claude Code para cada sessão.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Diretórios extras do Claude Code") {
                ForEach(model.settings.extraConfigDirs, id: \.self) { d in
                    HStack {
                        Text(d).font(.callout.monospaced())
                        Spacer()
                        Button(role: .destructive) { model.settings.extraConfigDirs.removeAll { $0 == d } } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                    }
                }
                HStack {
                    TextField("Caminho (ex.: ~/.claude-trabalho)", text: $newDir)
                    Button("Adicionar") {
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
                        Text("Estado atual: \(director.state.rawValue)").font(.callout).foregroundStyle(.secondary)
                        if let b = director.bubble { Text("“\(b.text)”").font(.callout.italic()) }
                        HStack {
                            Picker("Animação", selection: $previewState) {
                                ForEach(ClawdState.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                            }
                            .frame(width: 200)
                            Button("Mostrar") { director.preview(previewState) }
                        }
                        Button("Fazer o Clawd falar") { director.sayPreview() }
                    }
                }
            }
            .onAppear { previewScene.apply(director.state, force: true) }
            .onChange(of: director.state) { _, s in previewScene.apply(s) }
            Form {
                Section("Comportamento") {
                    Toggle("Mostrar o Clawd", isOn: $model.settings.mascot.enabled)
                    Toggle("Caminhar pela ilha", isOn: $model.settings.mascot.walks)
                    Toggle("Pular", isOn: $model.settings.mascot.jumps)
                }
                Section("Falas") {
                    Toggle("Silenciar o Clawd", isOn: $model.settings.mascot.muted)
                    Picker("Frequência de comentários", selection: $model.settings.mascot.frequency) {
                        ForEach(SpeechFrequency.allCases, id: \.self) { Text($0.displayName).tag($0) }
                    }
                    Picker("Personalidade", selection: $model.settings.mascot.personality) {
                        ForEach(PersonalityStyle.allCases, id: \.self) { Text($0.displayName).tag($0) }
                    }
                    Toggle("Mostrar falas no modo compacto", isOn: $model.settings.mascot.showBubbleInCompact)
                    Text("Alertas importantes sempre aparecem; a frequência controla só os comentários espontâneos. \(PhraseBook.totalLineCount) falas disponíveis.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
        }
    }
}
