import AppKit
import SwiftUI

public enum Theme {
    static let clawd = Color(red: 0.851, green: 0.467, blue: 0.341)
    static let islandBlack = Color.black
    static let cardFill = Color.white.opacity(0.06)
    static let cardStroke = Color.white.opacity(0.08)
    static let secondaryText = Color.white.opacity(0.6)
    static let tertiaryText = Color.white.opacity(0.38)

    static func color(_ level: UsageLevel) -> Color {
        switch level {
        case .green: Color(red: 0.20, green: 0.84, blue: 0.42)
        case .yellow: Color(red: 1.0, green: 0.80, blue: 0.16)
        case .red: Color(red: 1.0, green: 0.30, blue: 0.27)
        case .sleeping: Color(red: 0.70, green: 0.45, blue: 1.0)
        case .unavailable: Color.white.opacity(0.35)
        }
    }

    static func color(_ status: ConnectionStatus) -> Color {
        switch status {
        case .connected: color(.green)
        case .refreshing, .unknown: Color.white.opacity(0.5)
        case .rateLimited: color(.yellow)
        case .expiredToken, .authFailed, .disconnected: color(.red)
        case .unavailable, .disabled: Color.white.opacity(0.3)
        }
    }

    static let spring = Animation.spring(response: 0.42, dampingFraction: 0.82)
    /// Opening: unhurried and critically damped — grows smoothly with no bounce.
    static let islandOpen = Animation.spring(response: 0.62, dampingFraction: 0.9, blendDuration: 0.1)
    /// Closing: a bit quicker, fully damped so it tucks back into the notch.
    static let islandClose = Animation.spring(response: 0.5, dampingFraction: 1.0)
    static let hover = Animation.spring(response: 0.3, dampingFraction: 0.75)
    static let snappy = Animation.spring(response: 0.3, dampingFraction: 0.9)
}

// MARK: - Reusable components

/// Circular gauge showing the remaining fraction.
struct UsageRing: View {
    var window: UsageWindow?
    var level: UsageLevel
    var lineWidth: CGFloat = 3
    /// false = ring fills with usage (like Claude's /usage); true = ring shows what's left.
    var showsRemaining = false

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.12), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: window.map { CGFloat(min(1, max(0, showsRemaining ? $0.remaining : $0.utilization))) } ?? 0)
                .stroke(Theme.color(level), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(Theme.spring, value: window?.utilization)
        }
    }
}

/// Horizontal bar of utilization with label, percent and reset countdown.
struct UsageBar: View {
    var window: UsageWindow?
    var title: String
    var thresholds: UsageThresholds
    var now: Date
    var compact = false

    var body: some View {
        let level = thresholds.level(for: window)
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(title).font(.system(size: compact ? 10 : 11, weight: .medium)).foregroundStyle(Theme.secondaryText)
                Spacer(minLength: 4)
                if let w = window {
                    Text("\(Int((w.utilization * 100).rounded()))%")
                        .font(.system(size: compact ? 10 : 11, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(Theme.color(level))
                } else {
                    Text("—").font(.system(size: 11)).foregroundStyle(Theme.tertiaryText)
                }
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.1))
                    Capsule().fill(Theme.color(level).gradient)
                        .frame(width: geo.size.width * CGFloat(min(1, max(0, window?.utilization ?? 0))))
                        .animation(Theme.spring, value: window?.utilization)
                }
            }
            .frame(height: compact ? 4 : 6)
            if !compact {
                Text(resetText).font(.system(size: 10)).foregroundStyle(Theme.tertiaryText)
            }
        }
    }

    private var resetText: String {
        guard let w = window else { return L("Data unavailable") }
        guard let r = w.resetsAt else { return L("Reset time unknown") }
        if r <= now { return L("Reset pending confirmation") }
        return L("Resets in %@", Countdown.format(r.timeIntervalSince(now)))
    }
}

struct LevelDot: View {
    var color: Color
    var size: CGFloat = 7
    var body: some View {
        Circle().fill(color).frame(width: size, height: size)
            .shadow(color: color.opacity(0.7), radius: 3)
    }
}

struct Pill: View {
    var text: String
    var color: Color = .white.opacity(0.12)
    var body: some View {
        Text(text).font(.system(size: 9.5, weight: .semibold))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(color, in: Capsule())
    }
}

/// Native vibrancy (blur) behind SwiftUI content.
struct VisualEffectBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var blending: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material; v.blendingMode = blending; v.state = .active
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {
        v.material = material; v.blendingMode = blending
    }
}

/// Glass card used across the dashboard.
struct GlassCard<Content: View>: View {
    var padding: CGFloat = 14
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.cardStroke))
    }
}

extension Date {
    var relativeDescription: String {
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: L10n.isPortuguese ? "pt_BR" : "en_US")
        f.unitsStyle = .short
        return f.localizedString(for: self, relativeTo: Date())
    }
}
