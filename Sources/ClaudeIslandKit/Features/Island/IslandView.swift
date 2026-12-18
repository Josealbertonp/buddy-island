import SwiftUI

/// Island silhouette: flush with the top edge, with small concave "flares" at the top corners so it
/// blends into the menu bar / notch, and rounded bottom corners.
struct IslandShape: Shape {
    static let flare: CGFloat = 6
    var bottomRadius: CGFloat

    var animatableData: CGFloat {
        get { bottomRadius }
        set { bottomRadius = newValue }
    }

    func path(in r: CGRect) -> Path {
        let f = Self.flare
        let rb = min(bottomRadius, (r.height) / 2, (r.width - 2 * f) / 2)
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.minX + f, y: r.minY + f), control: CGPoint(x: r.minX + f, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + f, y: r.maxY - rb))
        p.addQuadCurve(to: CGPoint(x: r.minX + f + rb, y: r.maxY), control: CGPoint(x: r.minX + f, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - f - rb, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.maxX - f, y: r.maxY - rb), control: CGPoint(x: r.maxX - f, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - f, y: r.minY + f))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.maxX - f, y: r.minY))
        p.closeSubpath()
        return p
    }
}

struct IslandView: View {
    @Bindable var vm: IslandViewModel
    var model: AppModel
    var director: ClawdDirector
    var stats: SystemStatsMonitor
    var openDashboard: () -> Void

    private var g: NotchGeometry { vm.geometry }
    private let f = IslandShape.flare
    /// Clawd fades out while the island morphs, then fades back in at the new spot (no jumps).
    @State private var stageVisible = true

    var body: some View {
        let size = vm.size
        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                IslandShape(bottomRadius: bottomRadius).fill(Color.black)

                Group {
                    switch vm.mode {
                    case .compact: compact
                    case .peek: peekView
                    case .expanded: expanded
                    }
                }
                .transition(.islandContent)

                // The tap target must be attached *before* `.position`, which expands the view to
                // fill the whole island — otherwise Clawd's tap area swallows every click (buttons too).
                ClawdStageView(scene: director.scene)
                    .allowsHitTesting(false)
                    .frame(width: stageRect.width, height: stageRect.height)
                    .opacity(model.settings.mascot.enabled && stageVisible ? 1 : 0)
                    .blur(radius: stageVisible ? 0 : 4)
                    .overlay {
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture {
                                DiagLog.write("clawd tap")
                                director.clicked()
                                if vm.mode != .expanded { vm.expand() }
                            }
                    }
                    .position(x: stageRect.midX, y: stageRect.midY)
            }
            .frame(width: size.width, height: size.height)
            .clipShape(IslandShape(bottomRadius: bottomRadius))
            // Soft, layered shadow that only grows with the island.
            .shadow(color: .black.opacity(vm.mode == .compact ? 0 : 0.35), radius: vm.mode == .compact ? 0 : 24, y: vm.mode == .compact ? 0 : 10)
            .shadow(color: .black.opacity(vm.mode == .compact ? 0 : 0.2), radius: 4, y: 2)
            // Subtle "breath" on hover in compact mode — a hint that it can open.
            .scaleEffect(vm.mode == .compact && vm.isHovering ? 1.035 : 1, anchor: .top)
            .animation(Theme.hover, value: vm.isHovering)
            .contentShape(IslandShape(bottomRadius: bottomRadius))
            .onTapGesture {
                DiagLog.write("swiftui tap mode=\(vm.mode)")
                if vm.mode == .peek, let action = vm.peek?.action {
                    perform(action)
                } else if vm.mode != .expanded {
                    vm.expand()
                }
            }
            .onHover { vm.isHovering = $0 }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(vm.mode == .compact ? Theme.islandClose : Theme.islandOpen, value: vm.mode)
        .animation(Theme.islandOpen, value: vm.peek)
        .onChange(of: vm.mode) { old, new in
            // Hide Clawd during the morph, bring him back once the shape has settled.
            withAnimation(.easeOut(duration: 0.12)) { stageVisible = false }
            let delay = new == .compact ? 0.32 : 0.42
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(delay))
                withAnimation(.easeOut(duration: 0.35)) { stageVisible = true }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func perform(_ action: PeekAction) {
        switch action {
        case .openAccessibilitySettings: AXTabFocuser.openSettings()
        case .installUpdate, .connectClaudeCode: vm.onAction?(action)
        }
        vm.collapse()
    }

    private var bottomRadius: CGFloat {
        switch vm.mode {
        case .compact: g.topHeight * 0.42
        case .peek: 22
        case .expanded: 30
        }
    }

    /// Where Clawd's stage sits in each presentation (island-local coordinates).
    private var stageRect: CGRect {
        switch vm.mode {
        case .compact:
            return CGRect(x: f + 8, y: 2, width: compactStageWidth, height: g.topHeight - 4)
        case .peek:
            return CGRect(x: f + 14, y: g.topHeight + 4, width: 74, height: 54)
        case .expanded:
            // Below the system card (8 top padding + 78 card + 8 spacing).
            return CGRect(x: f + 18, y: g.topHeight + 94, width: 176, height: 140)
        }
    }

    // MARK: Compact

    private var primary: Account? { model.displayAccount }
    private var primaryState: AccountState? { primary.map { model.state(for: $0) } }

    /// Clawd's room in the left wing; the rest holds the agent dots.
    private var compactStageWidth: CGFloat { (g.hasNotch ? NotchGeometry.wing : 72) - 24 }

    private var compact: some View {
        HStack(spacing: 0) {
            HStack(spacing: 0) {
                Color.clear.frame(width: f + 8 + compactStageWidth)
                AgentDots(agents: model.agents)
                    .frame(width: 14)
                Spacer(minLength: 0)
            }
            .frame(width: f + (g.hasNotch ? NotchGeometry.wing : 72))
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                let session = primaryState?.usage?.session
                let level = model.settings.thresholds.level(for: session)
                let remaining = model.settings.compactShowsRemaining
                let recentAlert = model.recentAlerts.first.flatMap { Date().timeIntervalSince($0.createdAt) < 60 ? $0 : nil }
                UsageRing(window: session, level: level, lineWidth: 2.6, showsRemaining: remaining)
                    .frame(width: max(12, g.topHeight - 16), height: max(12, g.topHeight - 16))
                    // Recent alert = small pulsing badge on the ring (no extra width in the tight wing).
                    .overlay(alignment: .topTrailing) {
                        if let recentAlert {
                            PulsingDot(color: Theme.color(model.primaryLevel), pulsing: true, size: 5)
                                .offset(x: 3, y: -3)
                                .help(recentAlert.title)
                        }
                    }
                if model.settings.showPercentInCompact {
                    Text(session.map { "\(Int(((remaining ? $0.remaining : $0.utilization) * 100).rounded()))%" } ?? "—")
                        .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(session == nil ? Theme.tertiaryText : Theme.color(level))
                        .lineLimit(1)
                        .fixedSize()          // never wrap "79%" into "79 / %"
                        .contentTransition(.numericText())
                }
            }
            .padding(.trailing, f + 10)
            .frame(width: (g.hasNotch ? NotchGeometry.wing : 120) + f, alignment: .trailing)
        }
        .frame(height: g.topHeight)
    }

    // MARK: Peek (Clawd steps out with a message)

    private var peekView: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: g.topHeight)
            HStack(spacing: 10) {
                Color.clear.frame(width: 74 + f + 10)
                VStack(alignment: .leading, spacing: 2) {
                    if let title = vm.peek?.title {
                        HStack(spacing: 5) {
                            if let s = vm.peek?.symbol { Image(systemName: s).font(.system(size: 10, weight: .bold)) }
                            Text(title).font(.system(size: 11, weight: .bold))
                        }
                        .foregroundStyle(Theme.color(vm.peek?.level ?? .unavailable))
                    }
                    Text(vm.peek?.message ?? "")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
                if let action = vm.peek?.action {
                    HStack(spacing: 3) {
                        Text(action.label)
                        Image(systemName: "arrow.up.right")
                    }
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .background(Theme.color(.green), in: Capsule())
                }
            }
            .padding(.trailing, f + 16)
            .frame(height: 58)
        }
    }

    // MARK: Expanded

    private var expanded: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.frame(height: g.topHeight)
            HStack(alignment: .top, spacing: 14) {
                // Left column: speech bubble + Clawd stage
                VStack(spacing: 8) {
                    SystemCard(snapshot: stats.snapshot)
                        .frame(width: 176, height: 78)
                    // Clawd's stage; the speech bubble floats above him only while he talks.
                    ZStack(alignment: .top) {
                        Color.clear.frame(width: 176, height: 140)
                        SpeechBubble(text: vm.peek?.message ?? director.bubble?.text, title: vm.peek?.title,
                                     level: vm.peek?.level ?? model.primaryLevel)
                            .frame(width: 176, height: 46)
                    }
                    Text(clawdCaption).font(.system(size: 9.5, weight: .medium)).foregroundStyle(Theme.tertiaryText)
                }
                accountsColumn
            }
            .padding(.leading, f + 18)
            .padding(.trailing, f + 16)
            .padding(.top, 8)
        }
    }

    private var clawdCaption: String {
        switch director.state {
        case .sleeping: L("%@ is sleeping 💤", director.tool.mascotName)
        case .working: L("%@ is working", director.tool.mascotName)
        case .panic: L("%@ is panicking!", director.tool.mascotName)
        case .worried: L("%@ is worried", director.tool.mascotName)
        case .happy: L("%@ is happy", director.tool.mascotName)
        default: model.activeSessions.isEmpty ? L("No active sessions")
            : model.activeSessions.count == 1 ? L("1 Claude Code session") : L("%@ Claude Code sessions", "\(model.activeSessions.count)")
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            LevelDot(color: Theme.color(model.primaryLevel), size: 6)
            Text("Claude Island").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
            Spacer()
            if let release = model.updates.available {
                Button { vm.onAction?(.installUpdate) } label: {
                    Image(systemName: "arrow.down.circle.fill").foregroundStyle(Theme.color(.green))
                }
                .help(L("Install %@", release.tag))
            }
            Button { DiagLog.write("button refresh"); Task { await model.refreshAll() } } label: {
                Image(systemName: "arrow.clockwise")
                    .rotationEffect(.degrees(model.isRefreshing ? 360 : 0))
                    .animation(model.isRefreshing ? .linear(duration: 1).repeatForever(autoreverses: false) : .default, value: model.isRefreshing)
            }
            .help(L("Refresh now"))
            Button { DiagLog.write("button dashboard"); openDashboard() } label: { Image(systemName: "square.grid.2x2") }.help(L("Open dashboard"))
            Button { DiagLog.write("button collapse"); vm.collapse() } label: { Image(systemName: "chevron.up") }.help(L("Collapse"))
        }
        .buttonStyle(IslandIconButtonStyle())
        .padding(.horizontal, f + 18)
    }

    private var accountsColumn: some View {
        VStack(alignment: .leading, spacing: 6) {
            if model.accounts.filter(\.isMonitored).isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L("No monitored accounts")).font(.system(size: 12, weight: .semibold))
                    Text(L("Open the dashboard to add or detect Claude accounts."))
                        .font(.system(size: 11)).foregroundStyle(Theme.secondaryText)
                    Button(L("Open dashboard"), action: openDashboard).controlSize(.small)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 6) {
                        ForEach(model.accounts.filter(\.isMonitored)) { a in
                            IslandAccountRow(account: a, state: model.state(for: a), thresholds: model.settings.thresholds, now: model.now)
                        }
                    }
                }
                // Accounts take only the room they need when agents are listed below.
                .frame(maxHeight: model.agents.isEmpty ? .infinity
                       : min(CGFloat(model.accounts.filter(\.isMonitored).count) * 84, 124))
                AgentsSection(agents: model.agents,
                              onOpen: { s in
                                  vm.collapse()
                                  Task { @MainActor in
                                      let result = await SessionActions.open(s)
                                      if let hint = SessionActions.hint(for: result, session: s) {
                                          let needsAX = !AXTabFocuser.isTrusted && result != .notFound
                                          vm.present(PeekContent(title: L("Open session"), message: hint, symbol: "arrow.up.forward.app",
                                                                 level: .green, duration: needsAX ? 10 : 6,
                                                                 action: needsAX ? .openAccessibilitySettings : nil))
                                      }
                                  }
                              },
                              onEnd: { s, force in
                                  let r = await SessionActions.end(s, force: force)
                                  await model.refreshSessions()
                                  return r
                              })
                footer
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.bottom, 12)
    }

    private var footer: some View {
        HStack(spacing: 6) {
            Image(systemName: "terminal").font(.system(size: 9))
            Text(model.activeSessions.isEmpty ? L("No active agents")
                 : L("%@ working · %@ waiting", "\(model.busySessions)", "\(model.waitingAgents)"))
            Spacer()
            if let next = model.upcomingResets.first, let r = next.window.resetsAt {
                Image(systemName: "timer").font(.system(size: 9))
                Text(L("%@ resets in %@", next.window.kind.shortName, Countdown.format(r.timeIntervalSince(model.now))))
            }
        }
        .font(.system(size: 10, weight: .medium))
        .foregroundStyle(Theme.tertiaryText)
    }
}

// MARK: - Delicate transitions

private struct IslandContentModifier: ViewModifier {
    var progress: Double  // 0 = hidden, 1 = visible
    func body(content: Content) -> some View {
        content
            .opacity(progress)
            .blur(radius: (1 - progress) * 6)
            .scaleEffect(0.97 + 0.03 * progress, anchor: .top)
            .offset(y: (1 - progress) * -4)
    }
}

extension AnyTransition {
    /// Content blooms in (fade + de-blur + tiny scale) *after* the shape starts growing,
    /// and simply fades out quickly when leaving so the shape can shrink cleanly.
    static var islandContent: AnyTransition {
        .asymmetric(
            insertion: .modifier(active: IslandContentModifier(progress: 0), identity: IslandContentModifier(progress: 1))
                .animation(.easeOut(duration: 0.32).delay(0.14)),
            removal: .modifier(active: IslandContentModifier(progress: 0), identity: IslandContentModifier(progress: 1))
                .animation(.easeIn(duration: 0.1))
        )
    }
}

struct IslandAccountRow: View {
    var account: Account
    var state: AccountState
    var thresholds: UsageThresholds
    var now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                LevelDot(color: Theme.color(state.status), size: 5)
                Text(account.name).font(.system(size: 11.5, weight: .semibold)).lineLimit(1)
                if account.aiTool != .claude { ToolBadge(tool: account.aiTool) }
                if account.isPrimary { Image(systemName: "star.fill").font(.system(size: 8)).foregroundStyle(Theme.clawd) }
                Pill(text: account.kind.displayName.replacingOccurrences(of: "Claude ", with: ""))
                Spacer(minLength: 4)
                Text(updatedText).font(.system(size: 9.5)).foregroundStyle(Theme.tertiaryText)
            }
            if account.auth == .adminAPIKey {
                if let api = state.apiUsage {
                    HStack {
                        Text(L("7d: %@ in · %@ out", api.totalInput.formatted(), api.totalOutput.formatted()))
                        Spacer()
                        if let c = api.totalCostUSD { Text(c, format: .currency(code: "USD")) }
                    }
                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(Theme.secondaryText)
                } else { unavailable }
            } else if let usage = state.usage {
                HStack(spacing: 12) {
                    UsageBar(window: usage.session, title: L("Session 5h"), thresholds: thresholds, now: now, compact: true)
                    UsageBar(window: usage.weekly, title: L("Weekly"), thresholds: thresholds, now: now, compact: true)
                }
                HStack {
                    Text(resetLine(usage.session, label: "5h"))
                    Spacer()
                    Text(resetLine(usage.weekly, label: "7d"))
                }
                .font(.system(size: 9.5)).foregroundStyle(Theme.tertiaryText)
            } else { unavailable }
        }
        .padding(9)
        .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    private var unavailable: some View {
        Text(state.lastError ?? state.status.displayName)
            .font(.system(size: 10.5)).foregroundStyle(Theme.secondaryText).lineLimit(2)
    }

    private var updatedText: String {
        guard let d = state.lastUpdated else { return state.status.displayName }
        return d.relativeDescription
    }

    private func resetLine(_ w: UsageWindow?, label: String) -> String {
        guard let w else { return L("%@: unavailable", label) }
        guard let r = w.resetsAt else { return L("%@: reset time unknown", label) }
        return r > now ? L("%@ resets in %@", label, Countdown.format(r.timeIntervalSince(now))) : L("%@: waiting for reset", label)
    }
}

struct SpeechBubble: View {
    var text: String?
    var title: String?
    var level: UsageLevel

    var body: some View {
        ZStack {
            if let text {
                VStack(alignment: .leading, spacing: 1) {
                    if let title { Text(title).font(.system(size: 9.5, weight: .bold)).foregroundStyle(Theme.color(level)) }
                    Text(text).font(.system(size: 10.5, weight: .medium)).foregroundStyle(.black.opacity(0.85))
                        .lineLimit(3).minimumScaleFactor(0.75)
                }
                .padding(.horizontal, 9).padding(.vertical, 6)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .background(Color.white.opacity(0.92), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .transition(.scale(scale: 0.85, anchor: .bottom).combined(with: .opacity))
                .id(text)
            }
        }
        .animation(Theme.spring, value: text)
    }
}

struct IslandIconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white.opacity(configuration.isPressed ? 0.5 : 0.8))
            .frame(width: 22, height: 22)
            .background(Color.white.opacity(configuration.isPressed ? 0.18 : 0.08), in: Circle())
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
    }
}
