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
                SectionHeader(L("Claude Code sessions on this Mac"))
                Spacer()
                Toggle(L("Show ended"), isOn: $showEnded).toggleStyle(.switch).controlSize(.small)
            }
            let list = showEnded ? model.sessions : model.activeSessions
            if list.isEmpty {
                GlassCard { Text(L("No sessions detected.")).foregroundStyle(.secondary) }
            } else {
                GlassCard(padding: 0) {
                    Table(list) {
                        TableColumn(L("Agent")) { s in
                            VStack(alignment: .leading, spacing: 1) {
                                Text(s.displayTitle).font(.callout.weight(.medium)).lineLimit(1)
                                Text(s.cwd ?? s.projectName).font(.caption2).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                            }
                            .help(s.lastPrompt.map { L("Last prompt: %@", $0) } ?? "")
                        }
                        TableColumn(L("Status")) { s in
                            HStack(spacing: 6) {
                                LevelDot(color: !s.isAlive ? .gray : s.isWorking ? Theme.clawd : Theme.color(.green), size: 6)
                                Text(!s.isAlive ? L("Ended") : s.isWorking ? L("Working") : s.isWaiting ? L("Waiting for you") : s.displayStatus)
                            }
                        }
                        .width(110)
                        TableColumn(L("In status for")) { s in
                            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                                Text(s.statusSince.map { Elapsed.format(ctx.date.timeIntervalSince($0)) } ?? "—").monospacedDigit()
                            }
                        }
                        .width(90)
                        TableColumn("PID") { s in Text(String(s.pid)).monospacedDigit() }.width(60)
                        TableColumn(L("Account")) { s in
                            Text(s.accountId.flatMap { id in model.accounts.first { $0.id == id }?.name } ?? L("Unidentified"))
                                .foregroundStyle(s.accountId == nil ? .secondary : .primary)
                        }
                        TableColumn(L("Configuration")) { s in
                            Text(s.configDir.replacingOccurrences(of: FileManager.default.homeDirectoryForCurrentUser.path, with: "~"))
                                .font(.caption.monospaced()).foregroundStyle(.secondary)
                        }
                        TableColumn(L("Updated")) { s in Text(s.updatedAt?.relativeDescription ?? "—").foregroundStyle(.secondary) }.width(110)
                        TableColumn(L("Actions")) { s in
                            HStack(spacing: 6) {
                                Button { Task { await SessionActions.open(s) } } label: { Label(L("Open"), systemImage: "arrow.up.forward.app") }
                                    .help(L("Bring this session's terminal to the front"))
                                Button(role: .destructive) { pendingEnd = s } label: { Label(L("End"), systemImage: "xmark.circle") }
                                    .help(L("End this Claude Code session"))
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
            Text(LocalizedStringKey(L("Each session's account is identified by its configuration directory. Sessions opened with `claude-<account>` (token via environment variable) use the default directory, so the account may not be identifiable.")))
                .font(.caption).foregroundStyle(.secondary)
        }
        .alert(L("End session?"), isPresented: Binding(get: { pendingEnd != nil }, set: { if !$0 { pendingEnd = nil } })) {
            Button(L("End"), role: .destructive) { if let s = pendingEnd { end(s, force: false) } }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text(L("“%@” will be closed as if its terminal were closed. The conversation history stays saved and can be resumed with claude --resume.", pendingEnd?.displayTitle ?? ""))
        }
        .alert(L("The session didn't close"), isPresented: Binding(get: { stubborn != nil }, set: { if !$0 { stubborn = nil } })) {
            Button(L("Force end"), role: .destructive) { if let s = stubborn { end(s, force: true) } }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text(L("The process is still running. Forcing it may interrupt a write in progress."))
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
