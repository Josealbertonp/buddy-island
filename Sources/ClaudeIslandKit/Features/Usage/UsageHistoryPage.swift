import Charts
import SwiftUI

struct UsageHistoryPage: View {
    var model: AppModel
    @State private var accountId: UUID?
    @State private var range: Range = .day
    @State private var samples: [UsageSample] = []
    @State private var resets: [ResetRecord] = []
    @State private var apiDays: [APIUsageDay] = []

    enum Range: String, CaseIterable, Identifiable {
        case day = "24h", week = "7 days", month = "30 days"
        var id: String { rawValue }
        var title: String { L(rawValue) }
        var seconds: TimeInterval { switch self { case .day: 86400; case .week: 7 * 86400; case .month: 30 * 86400 } }
    }

    private var account: Account? { model.accounts.first { $0.id == accountId } ?? model.primaryAccount ?? model.accounts.first }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Picker(L("Account"), selection: Binding(get: { account?.id }, set: { accountId = $0 })) {
                    ForEach(model.accounts) { Text($0.name).tag(Optional($0.id)) }
                }
                .frame(maxWidth: 280)
                Spacer()
                Picker(L("Period"), selection: $range) { ForEach(Range.allCases) { Text($0.title).tag($0) } }
                    .pickerStyle(.segmented).frame(width: 240)
            }

            if let account, account.auth == .adminAPIKey {
                SectionHeader(L("Tokens per day (API)"))
                GlassCard {
                    if apiDays.isEmpty { empty } else {
                        Chart(apiDays, id: \.day) { d in
                            BarMark(x: .value(L("Day"), d.day, unit: .day), y: .value("Tokens", d.inputTokens + d.outputTokens))
                                .foregroundStyle(Theme.clawd.gradient)
                        }
                        .frame(height: 220)
                    }
                }
                if apiDays.contains(where: { $0.costUSD != nil }) {
                    SectionHeader(L("Cost per day (USD)"))
                    GlassCard {
                        Chart(apiDays.filter { $0.costUSD != nil }, id: \.day) { d in
                            LineMark(x: .value(L("Day"), d.day, unit: .day), y: .value("USD", d.costUSD ?? 0))
                            PointMark(x: .value(L("Day"), d.day, unit: .day), y: .value("USD", d.costUSD ?? 0))
                        }
                        .foregroundStyle(Theme.color(.green))
                        .frame(height: 180)
                    }
                }
            } else {
                SectionHeader(L("Utilization over time"))
                GlassCard {
                    if samples.isEmpty { empty } else {
                        Chart {
                            ForEach(samples.filter { $0.window == .session || $0.window == .weekly }) { s in
                                LineMark(x: .value(L("Time"), s.fetchedAt), y: .value(L("Usage"), s.utilization * 100))
                                    .foregroundStyle(by: .value(L("Window"), s.window.displayName))
                                    .interpolationMethod(.monotone)
                            }
                            RuleMark(y: .value(L("Limit"), 100)).foregroundStyle(.red.opacity(0.4)).lineStyle(.init(dash: [4]))
                            ForEach(resets.filter { $0.resetAt > Date().addingTimeInterval(-range.seconds) }) { r in
                                RuleMark(x: .value(L("Reset"), r.resetAt)).foregroundStyle(.purple.opacity(0.35))
                            }
                        }
                        .chartYScale(domain: 0...105)
                        .chartYAxis { AxisMarks(values: [0, 25, 50, 75, 100]) { v in AxisGridLine(); AxisValueLabel("\(v.as(Int.self) ?? 0)%") } }
                        .chartForegroundStyleScale([UsageWindowKind.session.displayName: Theme.clawd, UsageWindowKind.weekly.displayName: Color(red: 0.45, green: 0.6, blue: 1)])
                        .frame(height: 240)
                    }
                }
                SectionHeader(L("Reset history"))
                GlassCard {
                    if resets.isEmpty {
                        Text(L("No resets recorded yet. They appear when Claude Island sees a window renew."))
                            .foregroundStyle(.secondary).font(.callout)
                    } else {
                        VStack(spacing: 6) {
                            ForEach(resets.prefix(20)) { r in
                                HStack {
                                    Text(r.window.displayName)
                                    Spacer()
                                    Text(L("peak %@%", "\(Int(r.peakUtilization * 100))")).foregroundStyle(.secondary).monospacedDigit()
                                    Text(r.resetAt.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(.secondary)
                                }
                                .font(.callout)
                            }
                        }
                    }
                }
            }
        }
        .task(id: "\(account?.id.uuidString ?? "")-\(range.rawValue)-\(model.states[account?.id ?? UUID()]?.lastUpdated?.timeIntervalSince1970 ?? 0)") {
            await load()
        }
    }

    private var empty: some View {
        Text(L("No data for this period. History is recorded on every refresh."))
            .foregroundStyle(.secondary).font(.callout).frame(maxWidth: .infinity, minHeight: 120)
    }

    private func load() async {
        guard let a = account else { return }
        let since = Date().addingTimeInterval(-range.seconds)
        samples = (try? await model.history.samples(accountId: a.id, since: since)) ?? []
        resets = (try? await model.history.resets(accountId: a.id)) ?? []
        apiDays = (try? await model.history.apiUsage(accountId: a.id, since: since)) ?? []
    }
}
