import AppKit
import Observation
import SpriteKit
import SwiftUI

/// Connects real events → state machine → scene + speech bubble.
@MainActor
@Observable
public final class ClawdDirector {
    public private(set) var state: ClawdState = .idle
    public private(set) var bubble: SpeechLine?
    public private(set) var mood: ClawdMood = .unknown
    /// Which AI's mascot is on stage.
    public private(set) var tool: AITool = .claude

    @ObservationIgnored let scene = ClawdScene(size: CGSize(width: 80, height: 30))
    @ObservationIgnored private var machine = ClawdStateMachine()
    @ObservationIgnored private var speech = SpeechEngine()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var bubbleTask: Task<Void, Never>?
    @ObservationIgnored private var settings = MascotSettings()
    @ObservationIgnored private var greeted = false
    @ObservationIgnored private var previewUntil = Date.distantPast
    /// Called when Clawd says something worth surfacing in compact mode.
    @ObservationIgnored public var onSpeech: ((SpeechLine) -> Void)?

    public init() {}

    public func start() {
        scene.apply(.idle, force: true)
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    public func apply(settings: MascotSettings) {
        self.settings = settings
        speech.style = settings.personality
        speech.frequency = settings.frequency
        speech.muted = settings.muted || !settings.enabled
        machine.allowWalking = settings.walks
        machine.allowJumping = settings.jumps
        scene.isPaused = !settings.enabled
    }

    /// Switches the mascot (Clawd, Codi, Gemi, Cursy) with a pop-in animation.
    public func setTool(_ t: AITool) {
        guard t != tool else { return }
        tool = t
        scene.setTool(t)
        DiagLog.write("mascot → \(t.mascotName)")
    }

    /// Feed real usage state.
    public func update(level: UsageLevel, busySessions: Int) {
        let newMood = ClawdMood(level: level)
        machine.handle(.sessionsBusy(busySessions > 0), now: Date())
        if newMood != machine.mood {
            machine.setMood(newMood, now: Date())
            mood = newMood
            sync()
        }
        if !greeted, level != .unavailable {
            greeted = true
            say(.greeting)
        }
    }

    public func handle(alert: IslandAlert) {
        machine.handle(.alert(alert.kind), now: Date())
        sync()
        say(SpeechCategory(alert: alert.kind), priority: alert.kind.priority,
            percentUsed: alert.percentUsed, minutes: alert.minutes ?? alert.minutesToReset,
            account: alert.accountName, agent: alert.subject)
    }

    public func clicked() {
        machine.handle(.clicked, now: Date())
        sync()
        say(machine.mood == .exhausted ? .sleeping : .clicked, priority: 1)
    }

    /// For previews/settings: forces a specific animation for a few seconds.
    public func preview(_ s: ClawdState) {
        machine.forceState(s, now: Date())
        previewUntil = Date().addingTimeInterval(5)
        sync()
    }

    public func sayPreview() {
        var tmp = speech
        tmp.muted = false
        if let line = tmp.speak(ambientCategory(), priority: 50) { show(line) }
    }

    private func tick() {
        guard settings.enabled, Date() >= previewUntil else { return }
        machine.tick(now: Date())
        sync()
        // Spontaneous lines — the engine enforces cooldown, frequency and mute.
        if Int.random(in: 0..<20) == 0 { say(ambientCategory()) }
    }

    private func ambientCategory() -> SpeechCategory {
        switch machine.mood {
        case .exhausted: .sleeping
        case .stressed: .concerned
        case .concerned: .concerned
        case .unknown: .noData
        case .chill:
            switch machine.state {
            case .walking: .walking
            case .working: .working
            default: .normal
            }
        }
    }

    private func say(_ c: SpeechCategory, priority: Int = 0, percentUsed: Int? = nil, minutes: Int? = nil,
                     account: String? = nil, agent: String? = nil) {
        guard let line = speech.speak(c, priority: priority, percentUsed: percentUsed, minutes: minutes,
                                      account: account, agent: agent) else { return }
        show(line)
    }

    /// Says a fixed line with a celebration (used by the easter egg). Bypasses mute/frequency.
    public func celebrate(_ text: String, duration: TimeInterval = 7) {
        greeted = true
        machine.forceState(.happy, now: Date())
        previewUntil = Date().addingTimeInterval(duration)
        sync()
        show(SpeechLine(text: text, category: .greeting, priority: 200, duration: duration))
    }

    private func show(_ line: SpeechLine) {
        bubble = line
        // Alerts keep their emotional animation (panic, happy…); calm states switch to "talking".
        if machine.state == .idle || machine.state == .walking {
            machine.handle(.talk(line.duration), now: Date())
            sync()
        }
        onSpeech?(line)
        bubbleTask?.cancel()
        bubbleTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(line.duration))
            guard !Task.isCancelled else { return }
            self?.bubble = nil
        }
    }

    private func sync() {
        if state != machine.state {
            state = machine.state
            scene.apply(state)
            Log.mascot.debug("Clawd → \(self.state.rawValue, privacy: .public)")
        }
    }
}

/// Hosts the shared Clawd scene in an `SKView` with a transparent background.
struct ClawdStageView: NSViewRepresentable {
    let scene: SKScene

    func makeNSView(context: Context) -> SKView {
        let v = PassthroughSKView()
        v.allowsTransparency = true
        v.preferredFramesPerSecond = 30
        v.ignoresSiblingOrder = true
        v.presentScene(scene)
        return v
    }

    func updateNSView(_ v: SKView, context: Context) {
        if v.scene !== scene { v.presentScene(scene) }
    }

    /// Lets clicks fall through to SwiftUI gestures above/below.
    final class PassthroughSKView: SKView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
