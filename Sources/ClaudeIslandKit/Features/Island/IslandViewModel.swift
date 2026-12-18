import Foundation
import Observation

/// Content shown when the island "peeks" (Clawd steps out to deliver a message).
public struct PeekContent: Equatable, Sendable {
    public var title: String?
    public var message: String
    public var symbol: String?
    public var level: UsageLevel
    public var duration: TimeInterval
    /// Optional action performed when the user clicks the message.
    public var action: PeekAction? = nil
}

public enum PeekAction: Equatable, Sendable {
    case openAccessibilitySettings
    case installUpdate
    case connectClaudeCode

    public var label: String {
        switch self {
        case .openAccessibilitySettings: L("Allow")
        case .installUpdate: L("Update")
        case .connectClaudeCode: L("Connect")
        }
    }
}

@MainActor
@Observable
public final class IslandViewModel {
    public private(set) var mode: IslandMode = .compact
    public private(set) var peek: PeekContent?
    public var geometry: NotchGeometry
    public var isHovering = false

    @ObservationIgnored private var peekTask: Task<Void, Never>?
    @ObservationIgnored private var queue: [PeekContent] = []
    @ObservationIgnored public var onModeChange: ((IslandMode) -> Void)?
    /// Handles peek actions that need app-level services (e.g. installing an update).
    @ObservationIgnored public var onAction: ((PeekAction) -> Void)?

    public init(geometry: NotchGeometry) {
        self.geometry = geometry
    }

    public var size: CGSize { geometry.size(for: mode) }

    public func expand() { setMode(.expanded) }

    public func collapse() {
        if let next = queue.first { queue.removeFirst(); show(next) } else { setMode(.compact) }
    }

    public func toggle() { mode == .expanded ? collapse() : expand() }

    /// Shows a message in the island. Alerts queue up; while expanded, the content is shown inline.
    public func present(_ content: PeekContent) {
        if mode == .expanded { peek = content; schedulePeekEnd(content.duration, collapseAfter: false); return }
        if mode == .peek, let current = peek, (current.title != nil) && content.title == nil { return } // don't replace alerts with chatter
        if mode == .peek, content.title != nil, peek?.title != nil {
            queue.append(content); return
        }
        show(content)
    }

    private func show(_ content: PeekContent) {
        peek = content
        setMode(.peek)
        schedulePeekEnd(content.duration, collapseAfter: true)
    }

    private func schedulePeekEnd(_ duration: TimeInterval, collapseAfter: Bool) {
        peekTask?.cancel()
        peekTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled, let self else { return }
            if collapseAfter, self.mode == .peek, !self.isHovering { self.collapse() }
            else if !collapseAfter { self.peek = nil }
            else if self.mode == .peek { self.schedulePeekEnd(1.5, collapseAfter: true) }
        }
    }

    private func setMode(_ m: IslandMode) {
        guard m != mode else { return }
        if m == .compact { peek = nil }
        mode = m
        onModeChange?(m)
    }
}
