import SwiftUI

struct SessionsPage: View {
    var model: AppModel
    @State private var showEnded = false
    @State private var pendingEnd: ClaudeSession?
    @State private var stubborn: ClaudeSession?
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                SectionHeader("Sessões do Claude Code neste Mac")
                Spacer()
                Toggle("Mostrar encerradas", isOn: $showEnded).toggleStyle(.switch).controlSize(.small)
            }
            let list = showEnded ? model.sessions : model.activeSessions
            if list.isEmpty {
                GlassCard { Text("Nenhuma sessão detectada.").foregroundStyle(.secondary) }
            } else {
                GlassCard(padding: 0) {
                    Table(list) {
                        TableColumn("Agente") { s in
                            VStack(alignment: .leading, spacing: 1) {
                                Text(s.displayTitle).font(.callout.weight(.medium)).lineLimit(1)
                                Text(s.cwd ?? s.projectName).font(.caption2).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                            }
                            .help(s.lastPrompt.map { "Último pedido: \($0)" } ?? "")
                        }
                        TableColumn("Estado") { s in
                            HStack(spacing: 6) {
                                LevelDot(color: !s.isAlive ? .gray : s.isWorking ? Theme.clawd : Theme.color(.green), size: 6)
                                Text(!s.isAlive ? "Encerrada" : s.isWorking ? "Trabalhando" : s.isWaiting ? "Esperando você" : s.displayStatus)
                            }
                        }
                        .width(110)
                        TableColumn("No estado há") { s in
                            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                                Text(s.statusSince.map { Elapsed.format(ctx.date.timeIntervalSince($0)) } ?? "—").monospacedDigit()
                            }
                        }
                        .width(90)
                        TableColumn("PID") { s in Text(String(s.pid)).monospacedDigit() }.width(60)
                        TableColumn("Conta") { s in
                            Text(s.accountId.flatMap { id in model.accounts.first { $0.id == id }?.name } ?? "Não identificada")
                                .foregroundStyle(s.accountId == nil ? .secondary : .primary)
                        }
                        TableColumn("Configuração") { s in
                            Text(s.configDir.replacingOccurrences(of: FileManager.default.homeDirectoryForCurrentUser.path, with: "~"))
                                .font(.caption.monospaced()).foregroundStyle(.secondary)
                        }
                        TableColumn("Atualizada") { s in Text(s.updatedAt?.relativeDescription ?? "—").foregroundStyle(.secondary) }.width(110)
                        TableColumn("Ações") { s in
                            HStack(spacing: 6) {
                                Button { SessionActions.open(s) } label: { Label("Abrir", systemImage: "arrow.up.forward.app") }
                                    .help("Trazer o terminal desta sessão para frente")
                                Button(role: .destructive) { pendingEnd = s } label: { Label("Encerrar", systemImage: "xmark.circle") }
                                    .help("Encerrar esta sessão do Claude Code")
                            }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                            .disabled(!s.isAlive)
                        }
                        .width(70)
                    }
                    .frame(minHeight: 260)
                    .scrollContentBackground(.hidden)
                }
            }
            if let message { Text(message).font(.caption).foregroundStyle(.orange) }
            Text("A conta de cada sessão é identificada pelo diretório de configuração. Sessões abertas com `claude-<conta>` (token via variável de ambiente) usam o diretório padrão, então a conta pode não ser identificável.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .alert("Encerrar sessão?", isPresented: Binding(get: { pendingEnd != nil }, set: { if !$0 { pendingEnd = nil } })) {
            Button("Encerrar", role: .destructive) { if let s = pendingEnd { end(s, force: false) } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("“\(pendingEnd?.displayTitle ?? "")” será fechada como se o terminal fosse fechado. O histórico da conversa continua salvo e pode ser retomado com claude --resume.")
        }
        .alert("A sessão não fechou", isPresented: Binding(get: { stubborn != nil }, set: { if !$0 { stubborn = nil } })) {
            Button("Forçar encerramento", role: .destructive) { if let s = stubborn { end(s, force: true) } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("O processo ainda está rodando. Forçar pode interromper uma escrita em andamento.")
        }
    }

    private func end(_ s: ClaudeSession, force: Bool) {
        Task {
            let r = await SessionActions.end(s, force: force)
            await model.refreshSessions()
            switch r {
            case .ended, .notRunning: message = nil
            case .stillRunning: stubborn = s
            case .refused(let m): message = m
            }
        }
    }
}
