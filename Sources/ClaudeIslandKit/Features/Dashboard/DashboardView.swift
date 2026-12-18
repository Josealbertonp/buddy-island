import SwiftUI

enum DashboardPage: String, CaseIterable, Identifiable {
    case dashboard, accounts, sessions, history, settings, mascot
    var id: String { rawValue }
    var title: String {
        switch self {
        case .dashboard: "Dashboard"
        case .accounts: "Contas"
        case .sessions: "Sessões"
        case .history: "Histórico de uso"
        case .settings: "Ajustes"
        case .mascot: "Clawd"
        }
    }
    var symbol: String {
        switch self {
        case .dashboard: "square.grid.2x2.fill"
        case .accounts: "person.2.fill"
        case .sessions: "terminal.fill"
        case .history: "chart.xyaxis.line"
        case .settings: "gearshape.fill"
        case .mascot: "face.smiling.inverse"
        }
    }
}

@MainActor
@Observable
final class DashboardNavigation {
    var page: DashboardPage = .dashboard
}

struct DashboardView: View {
    var model: AppModel
    var director: ClawdDirector
    @Bindable var nav: DashboardNavigation

    var body: some View {
        NavigationSplitView {
            List(DashboardPage.allCases, selection: Binding(get: { nav.page }, set: { if let p = $0 { nav.page = p } })) { page in
                Label(page.title, systemImage: page.symbol).tag(page)
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200)
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 8) {
                    LevelDot(color: Theme.color(model.primaryLevel))
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Claude Island").font(.system(size: 11, weight: .semibold))
                        Text(model.primaryLevel.displayName).font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(12)
            }
        } detail: {
            ScrollView {
                Group {
                    switch nav.page {
                    case .dashboard: OverviewPage(model: model, nav: nav)
                    case .accounts: AccountsPage(model: model)
                    case .sessions: SessionsPage(model: model)
                    case .history: UsageHistoryPage(model: model)
                    case .settings: SettingsPage(model: model)
                    case .mascot: MascotSettingsPage(model: model, director: director)
                    }
                }
                .padding(24)
                .frame(maxWidth: 980, alignment: .leading)
            }
            .background(Color(nsColor: .windowBackgroundColor))
            .navigationTitle(nav.page.title)
            .toolbar {
                ToolbarItem {
                    Button { Task { await model.refreshAll() } } label: {
                        Label("Atualizar", systemImage: "arrow.clockwise")
                    }
                    .disabled(model.isRefreshing)
                }
            }
        }
        .preferredColorScheme(.dark)
        .frame(minWidth: 820, minHeight: 560)
    }
}

// MARK: - Overview

struct OverviewPage: View {
    var model: AppModel
    var nav: DashboardNavigation

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                StatTile(title: "Contas", value: "\(model.accounts.count)", symbol: "person.2")
                StatTile(title: "Conectadas", value: "\(model.connectedCount)", symbol: "checkmark.seal")
                StatTile(title: "Sessões ativas", value: "\(model.activeSessions.count)", symbol: "terminal")
                StatTile(title: "Próximo reset", value: nextResetText, symbol: "timer")
            }

            SectionHeader("Consumo por conta")
            if model.accounts.isEmpty {
                GlassCard {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Nenhuma conta cadastrada").font(.headline)
                        Text("Detecte contas do Claude Code neste Mac ou adicione manualmente.").foregroundStyle(.secondary)
                        Button("Ir para Contas") { nav.page = .accounts }
                    }
                }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 12)], spacing: 12) {
                ForEach(model.accounts) { a in AccountUsageCard(account: a, model: model) }
            }

            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 10) {
                    SectionHeader("Próximos resets")
                    GlassCard {
                        if model.upcomingResets.isEmpty {
                            Text("Nenhum horário de reset informado pelos provedores.").foregroundStyle(.secondary).font(.callout)
                        } else {
                            VStack(alignment: .leading, spacing: 8) {
                                ForEach(Array(model.upcomingResets.prefix(6).enumerated()), id: \.offset) { _, item in
                                    HStack {
                                        Text(item.account.name).font(.callout.weight(.medium))
                                        Text(item.window.kind.displayName).font(.caption).foregroundStyle(.secondary)
                                        Spacer()
                                        if let r = item.window.resetsAt {
                                            Text(Countdown.format(r.timeIntervalSince(model.now))).monospacedDigit()
                                            Text(r, style: .time).foregroundStyle(.secondary).font(.caption)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 10) {
                    SectionHeader("Alertas recentes")
                    GlassCard {
                        if model.recentAlerts.isEmpty {
                            Text("Nenhum alerta ainda.").foregroundStyle(.secondary).font(.callout)
                        } else {
                            VStack(alignment: .leading, spacing: 8) {
                                ForEach(model.recentAlerts.prefix(6)) { a in AlertRow(alert: a) }
                            }
                        }
                    }
                }
            }
        }
    }

    private var nextResetText: String {
        guard let r = model.upcomingResets.first?.window.resetsAt else { return "—" }
        return Countdown.format(r.timeIntervalSince(model.now))
    }
}

struct AlertRow: View {
    var alert: IslandAlert
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: alert.kind.symbol).foregroundStyle(Theme.clawd).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(alert.title).font(.callout.weight(.medium))
                Text(alert.message).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
            Text(alert.createdAt.relativeDescription).font(.caption2).foregroundStyle(.tertiary)
        }
    }
}

struct StatTile: View {
    var title: String
    var value: String
    var symbol: String
    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 6) {
                Label(title, systemImage: symbol).font(.caption).foregroundStyle(.secondary)
                Text(value).font(.system(size: 24, weight: .semibold, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText())
            }
        }
    }
}

struct SectionHeader: View {
    var text: String
    init(_ t: String) { text = t }
    var body: some View { Text(text).font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary) }
}

struct AccountUsageCard: View {
    var account: Account
    var model: AppModel

    var body: some View {
        let st = model.state(for: account)
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    LevelDot(color: Theme.color(st.status))
                    Text(account.name).font(.headline).lineLimit(1)
                    if account.isPrimary { Image(systemName: "star.fill").foregroundStyle(Theme.clawd).font(.caption) }
                    Spacer()
                    Pill(text: account.kind.displayName)
                }
                if !account.isMonitored {
                    Text("Monitoramento desativado").foregroundStyle(.secondary).font(.callout)
                } else if account.auth == .adminAPIKey {
                    APIUsageSummary(usage: st.apiUsage, error: st.lastError)
                } else if let usage = st.usage {
                    ForEach(usage.windows, id: \.kind) { w in
                        UsageBar(window: w, title: w.kind.displayName, thresholds: model.settings.thresholds, now: model.now)
                    }
                } else {
                    Text(st.lastError ?? "Aguardando dados…").foregroundStyle(.secondary).font(.callout)
                }
                HStack {
                    Text(st.status.displayName)
                    Spacer()
                    if let u = st.lastUpdated { Text("Atualizado \(u.relativeDescription)") } else { Text("Nunca atualizado") }
                }
                .font(.caption).foregroundStyle(.tertiary)
            }
        }
    }
}

struct APIUsageSummary: View {
    var usage: APIUsage?
    var error: String?
    var body: some View {
        if let usage {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
                GridRow { Text("Entrada (7d)").foregroundStyle(.secondary); Text(usage.totalInput.formatted()).monospacedDigit() }
                GridRow { Text("Saída (7d)").foregroundStyle(.secondary); Text(usage.totalOutput.formatted()).monospacedDigit() }
                GridRow {
                    Text("Custo (7d)").foregroundStyle(.secondary)
                    if let c = usage.totalCostUSD { Text(c, format: .currency(code: "USD")) } else { Text("indisponível") }
                }
                if let r = usage.dataRefreshedAt {
                    GridRow { Text("Dados completos até").foregroundStyle(.secondary); Text(r, style: .relative) }
                }
            }
            .font(.callout)
        } else {
            Text(error ?? "Aguardando dados…").foregroundStyle(.secondary).font(.callout)
        }
    }
}
