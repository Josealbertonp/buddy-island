import SwiftUI

/// Formats an elapsed interval compactly: "45s", "3m 12s", "1h 04m".
enum Elapsed {
    static func format(_ t: TimeInterval) -> String {
        let s = max(0, Int(t))
        if s < 60 { return "\(s)s" }
        if s < 3600 { return String(format: "%dm %02ds", s / 60, s % 60) }
        return String(format: "%dh %02dm", s / 3600, (s % 3600) / 60)
    }
}

/// Compact-mode indicator: one dot per agent (max 4). Working = pulsing terracotta, waiting = green.
struct AgentDots: View {
    var agents: [ClaudeSession]

    var body: some View {
        VStack(spacing: 3) {
            ForEach(agents.prefix(4)) { a in
                PulsingDot(color: a.isWorking ? Theme.clawd : Theme.color(.green), pulsing: a.isWorking, size: 4.5)
            }
        }
        .animation(Theme.snappy, value: agents.map(\.status))
        .help(agents.isEmpty ? "" : agents.map { "\($0.isWorking ? "⚙︎" : "✓") \($0.displayTitle)" }.joined(separator: "\n"))
    }
}

struct PulsingDot: View {
    var color: Color
    var pulsing: Bool
    var size: CGFloat = 6
    @State private var on = false

    var body: some View {
        Circle().fill(color)
            .frame(width: size, height: size)
            .shadow(color: color.opacity(0.8), radius: pulsing && on ? 3 : 1)
            .opacity(pulsing ? (on ? 1 : 0.35) : 1)
            .onAppear { on = true }
            .animation(pulsing ? .easeInOut(duration: 0.8).repeatForever(autoreverses: true) : .default, value: on)
    }
}

typealias EndSessionAction = @MainActor (ClaudeSession, Bool) async -> SessionActions.EndResult

/// "Agents" section in the expanded island.
struct AgentsSection: View {
    var agents: [ClaudeSession]
    var onOpen: (ClaudeSession) -> Void
    var onEnd: EndSessionAction

    var body: some View {
        if !agents.isEmpty {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(L("AGENTS")).font(.system(size: 9, weight: .bold)).tracking(0.8)
                    Text("\(agents.count)").font(.system(size: 9, weight: .bold).monospacedDigit())
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Color.white.opacity(0.1), in: Capsule())
                    Spacer()
                }
                .foregroundStyle(Theme.tertiaryText)
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 4) {
                        ForEach(agents) { AgentRow(session: $0, onOpen: onOpen, onEnd: onEnd) }
                    }
                }
            }
            .transition(.opacity)
        }
    }
}

struct AgentRow: View {
    var session: ClaudeSession
    var onOpen: ((ClaudeSession) -> Void)? = nil
    var onEnd: EndSessionAction? = nil
    @State private var hovering = false
    @State private var endState: EndState = .none
    @State private var resetTask: Task<Void, Never>?

    enum EndState: Equatable { case none, confirm, ending, force, failed(String) }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let elapsed = ctx.date.timeIntervalSince(session.statusSince ?? ctx.date)
            let waitingLong = session.isWaiting && elapsed >= 5 * 60
            HStack(spacing: 8) {
                ZStack {
                    if session.isWorking {
                        Circle().stroke(Theme.clawd.opacity(0.25), lineWidth: 2)
                        Circle().trim(from: 0, to: 0.3)
                            .stroke(Theme.clawd, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                            .rotationEffect(.degrees(ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1) * 360))
                            .animation(.linear(duration: 1), value: ctx.date)
                    } else {
                        Image(systemName: waitingLong ? "hourglass" : "checkmark.circle.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(waitingLong ? Theme.color(.yellow) : Theme.color(.green))
                    }
                }
                .frame(width: 13, height: 13)

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(session.displayTitle)
                            .font(.system(size: 11, weight: .semibold))
                            .lineLimit(1).truncationMode(.tail)
                        ToolBadge(tool: session.tool)
                    }
                    Text("\(session.projectName) · \(session.isWorking ? L("working") : L("waiting for you"))")
                        .font(.system(size: 9.5))
                        .foregroundStyle(Theme.tertiaryText)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                if hovering || endState != .none { actions.transition(.opacity.combined(with: .move(edge: .trailing))) }
                Text(Elapsed.format(elapsed))
                    .font(.system(size: 10, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(session.isWorking ? Theme.clawd : (waitingLong ? Theme.color(.yellow) : Theme.color(.green)))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background((session.isWorking ? Theme.clawd : (waitingLong ? Theme.color(.yellow) : Theme.color(.green))).opacity(0.14),
                                in: Capsule())
                    .contentTransition(.numericText())
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(Theme.cardFill.opacity(hovering ? 1.8 : 1), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .onHover { h in withAnimation(Theme.snappy) { hovering = h } }
        .contentShape(Rectangle())
        .onTapGesture { if endState == .none { onOpen?(session) } }
        .help(session.lastPrompt.map { L("Last prompt: %@", $0) } ?? session.cwd ?? "")
    }

    @ViewBuilder private var actions: some View {
        HStack(spacing: 4) {
            switch endState {
            case .none:
                if let onOpen {
                    AgentActionButton(symbol: "arrow.up.forward.app", tint: .white) { onOpen(session) }
                        .help(L("Open in terminal"))
                }
                if onEnd != nil {
                    AgentActionButton(symbol: "xmark", tint: Theme.color(.red)) { arm(.confirm) }
                        .help(L("End session"))
                }
            case .confirm:
                AgentTextButton(text: L("End?"), tint: Theme.color(.red)) { run(force: false) }
            case .ending:
                ProgressView().controlSize(.mini).frame(width: 18)
            case .force:
                AgentTextButton(text: L("Force?"), tint: Theme.color(.red)) { run(force: true) }
            case .failed(let m):
                Text(m).font(.system(size: 9)).foregroundStyle(Theme.color(.yellow)).lineLimit(1).frame(maxWidth: 120)
            }
        }
    }

    /// Two-step confirmation that quietly disarms after a few seconds.
    private func arm(_ s: EndState) {
        withAnimation(Theme.snappy) { endState = s }
        resetTask?.cancel()
        resetTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            withAnimation(Theme.snappy) { endState = .none }
        }
    }

    private func run(force: Bool) {
        guard let onEnd else { return }
        resetTask?.cancel()
        withAnimation(Theme.snappy) { endState = .ending }
        Task { @MainActor in
            switch await onEnd(session, force) {
            case .ended, .notRunning: withAnimation(Theme.snappy) { endState = .none }
            case .stillRunning: arm(.force)
            case .refused(let m): arm(.failed(m))
            }
        }
    }
}

struct AgentActionButton: View {
    var symbol: String
    var tint: Color
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 9, weight: .bold))
                .foregroundStyle(tint.opacity(0.9))
                .frame(width: 18, height: 18)
                .background(tint.opacity(0.12), in: Circle())
        }
        .buttonStyle(.plain)
    }
}

struct AgentTextButton: View {
    var text: String
    var tint: Color
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(text).font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 7).padding(.vertical, 3)
                .background(tint.opacity(0.85), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Small coloured capsule naming the AI tool (Claude, Codex, Gemini, Cursor).
struct ToolBadge: View {
    var tool: AITool
    var body: some View {
        let c = tool.accentRGB
        let color = Color(red: c.0, green: c.1, blue: c.2)
        Text(tool.shortName)
            .font(.system(size: 8.5, weight: .bold))
            .foregroundStyle(color)
            .padding(.horizontal, 5).padding(.vertical, 1)
            .background(color.opacity(0.16), in: Capsule())
            .fixedSize()
    }
}
