import SwiftUI

/// Compact system card for the expanded island: RAM, CPU and Claude Code memory.
struct SystemCard: View {
    var snapshot: SystemSnapshot?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let s = snapshot {
                metric(symbol: "memorychip", label: "RAM",
                       value: "\(SystemStats.format(bytes: s.memoryUsed)) / \(SystemStats.format(bytes: s.memoryTotal))",
                       fraction: s.memoryFraction)
                metric(symbol: "cpu", label: "CPU",
                       value: s.cpuUsage.map { "\(Int(($0 * 100).rounded()))%" } ?? "…",
                       fraction: s.cpuUsage ?? 0)
                HStack(spacing: 5) {
                    Circle().fill(Theme.clawd).frame(width: 6, height: 6)
                    Text("Claude Code").foregroundStyle(Theme.secondaryText)
                    Spacer(minLength: 2)
                    Text(s.claudeProcesses == 0 ? "—" : "\(SystemStats.format(bytes: s.claudeMemory)) · \(s.claudeProcesses)")
                        .foregroundStyle(.white.opacity(0.85))
                        .monospacedDigit()
                }
                .font(.system(size: 9.5, weight: .medium))
                .help("Memória residente das sessões do Claude Code em execução")
            } else {
                Text("Lendo sistema…").font(.system(size: 10)).foregroundStyle(Theme.tertiaryText)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(.horizontal, 9).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .animation(Theme.snappy, value: snapshot)
    }

    private func metric(symbol: String, label: String, value: String, fraction: Double) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 8.5, weight: .semibold)).frame(width: 10)
                Text(label)
                Spacer(minLength: 2)
                Text(value).foregroundStyle(.white.opacity(0.85)).monospacedDigit().contentTransition(.numericText())
            }
            .font(.system(size: 9.5, weight: .medium))
            .foregroundStyle(Theme.secondaryText)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.1))
                    Capsule().fill(color(for: fraction).gradient)
                        .frame(width: geo.size.width * CGFloat(min(1, max(0, fraction))))
                }
            }
            .frame(height: 3)
        }
    }

    private func color(for f: Double) -> Color {
        f < 0.7 ? Theme.color(.green) : f < 0.85 ? Theme.color(.yellow) : Theme.color(.red)
    }
}
