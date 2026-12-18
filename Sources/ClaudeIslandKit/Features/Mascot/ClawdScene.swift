import AppKit
import SpriteKit

/// SpriteKit stage where Clawd lives. Purely presentational: the state machine decides *what*,
/// the scene decides *how* (frame animation, movement, props, particles).
@MainActor
final class ClawdScene: SKScene {
    private let clawd = SKSpriteNode()
    private let laptop = SKSpriteNode()
    private let mark = SKLabelNode(fontNamed: NSFont.systemFont(ofSize: 12, weight: .heavy).fontName)
    private(set) var current: ClawdState = .idle
    /// Which AI's mascot is shown (Clawd, Codi, Gemi, Cursy).
    private(set) var tool: AITool = .claude
    private var zzzTimerKey = "zzz"
    /// Pixel size of one sprite cell, derived from the stage height.
    private var cell: CGFloat = 2.5

    override init(size: CGSize) {
        super.init(size: size)
        scaleMode = .resizeFill
        backgroundColor = .clear
        anchorPoint = .zero

        clawd.anchorPoint = CGPoint(x: 0.5, y: 0)
        clawd.texture = ClawdSprites.frames(for: .idle).first
        addChild(clawd)

        laptop.anchorPoint = CGPoint(x: 0.5, y: 0)
        laptop.isHidden = true
        addChild(laptop)

        mark.fontSize = 12
        mark.fontColor = NSColor(calibratedRed: 1, green: 0.85, blue: 0.2, alpha: 1)
        mark.isHidden = true
        clawd.addChild(mark)

        layoutNodes(resetPosition: true)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func didChangeSize(_ oldSize: CGSize) {
        super.didChangeSize(oldSize)
        layoutNodes(resetPosition: oldSize.width < 1)
        if oldSize != size { apply(current, force: true) }
    }

    private var minX: CGFloat { clawd.size.width / 2 + 2 }
    private var maxX: CGFloat { max(minX, size.width - clawd.size.width / 2 - 2 - (laptop.isHidden ? 0 : laptop.size.width + 2)) }

    private func layoutNodes(resetPosition: Bool) {
        guard size.height > 1 else { return }
        cell = min(5.5, max(1.2, floor((size.height * 0.82 / 10) * 4) / 4))
        clawd.size = CGSize(width: 14 * cell, height: 10 * cell)
        laptop.size = CGSize(width: 9 * cell * 0.8, height: 6 * cell * 0.8)
        mark.fontSize = max(9, cell * 4)
        mark.position = CGPoint(x: 0, y: clawd.size.height / abs(clawd.yScale == 0 ? 1 : clawd.yScale) + 1)
        if resetPosition { clawd.position = CGPoint(x: size.width / 2, y: 1) }
        clawd.position.x = min(max(clawd.position.x, minX), maxX)
        clawd.position.y = 1
    }

    // MARK: State presentation

    /// Swaps the mascot with a little pop-in (scale + fade) and keeps the current animation.
    func setTool(_ newTool: AITool) {
        guard newTool != tool else { return }
        tool = newTool
        // Re-apply first (apply() clears running actions), then pop the new mascot in.
        apply(current, force: true)
        clawd.xScale = 0.2
        clawd.alpha = 0.3
        clawd.run(.group([.scaleX(to: 1, duration: 0.22), .fadeAlpha(to: 1, duration: 0.22)]), withKey: "poof")
    }

    func apply(_ state: ClawdState, force: Bool = false) {
        guard force || state != current else { return }
        current = state
        clawd.removeAllActions()
        laptop.removeAllActions()
        removeAction(forKey: zzzTimerKey)
        clawd.position.y = 1
        clawd.yScale = 1
        clawd.zRotation = 0
        laptop.isHidden = true
        mark.isHidden = true

        let frames = ClawdSprites.frames(for: state, tool: tool)
        clawd.texture = frames.first

        switch state {
        case .idle:
            let blink = ClawdSprites.texture(ClawdSprites.blink, tool: tool)
            let base = frames.first!
            let blinkCycle = SKAction.sequence([
                .setTexture(base), .wait(forDuration: 2.4, withRange: 2.0),
                .setTexture(blink), .wait(forDuration: 0.12),
            ])
            let breathe = SKAction.sequence([.scaleY(to: 0.96, duration: 0.9), .scaleY(to: 1.0, duration: 0.9)])
            clawd.run(.repeatForever(blinkCycle))
            clawd.run(.repeatForever(breathe), withKey: "breathe")

        case .walking:
            clawd.run(.repeatForever(.animate(with: frames, timePerFrame: 0.16)))
            walkLoop(speed: max(18, size.width / 6))

        case .jumping:
            let h = max(4, size.height * 0.35)
            let jump = SKAction.sequence([
                .moveBy(x: 0, y: h, duration: 0.25), .moveBy(x: 0, y: -h, duration: 0.25),
                .wait(forDuration: 0.15),
            ])
            jump.timingMode = .easeInEaseOut
            clawd.run(.sequence([.repeat(jump, count: 2), .setTexture(ClawdSprites.texture(ClawdSprites.idle, tool: tool))]))

        case .working:
            laptop.isHidden = false
            clawd.position.x = min(max(clawd.position.x, minX), maxX)
            clawd.xScale = abs(clawd.xScale)
            laptop.position = CGPoint(x: clawd.position.x + clawd.size.width / 2 + laptop.size.width / 2 - cell, y: 1)
            if laptop.position.x + laptop.size.width / 2 > size.width {
                clawd.position.x = size.width - laptop.size.width - clawd.size.width / 2 - 2
                laptop.position.x = clawd.position.x + clawd.size.width / 2 + laptop.size.width / 2 - cell
            }
            clawd.run(.repeatForever(.animate(with: frames, timePerFrame: 0.14)))
            let screens = [ClawdSprites.texture(ClawdSprites.laptopA), ClawdSprites.texture(ClawdSprites.laptopB)]
            laptop.texture = screens[0]
            laptop.run(.repeatForever(.animate(with: screens, timePerFrame: 0.3)))

        case .happy:
            clawd.run(.repeatForever(.animate(with: frames, timePerFrame: 0.25)))
            let hop = SKAction.sequence([.moveBy(x: 0, y: max(3, size.height * 0.2), duration: 0.18),
                                         .moveBy(x: 0, y: -max(3, size.height * 0.2), duration: 0.18),
                                         .wait(forDuration: 0.3)])
            clawd.run(.repeatForever(hop))

        case .worried:
            clawd.run(.repeatForever(.animate(with: frames, timePerFrame: 0.45)))
            let shake = SKAction.sequence([.moveBy(x: 1, y: 0, duration: 0.05), .moveBy(x: -2, y: 0, duration: 0.1),
                                           .moveBy(x: 1, y: 0, duration: 0.05), .wait(forDuration: 1.2)])
            clawd.run(.repeatForever(shake))

        case .panic:
            mark.text = "!"
            mark.isHidden = false
            mark.run(.repeatForever(.sequence([.fadeAlpha(to: 0.2, duration: 0.15), .fadeAlpha(to: 1, duration: 0.15)])))
            clawd.run(.repeatForever(.animate(with: frames, timePerFrame: 0.1)))
            panicLoop()

        case .tired:
            clawd.run(.sequence([.wait(forDuration: 0.3), .scaleY(to: 0.9, duration: 1.2)]))

        case .sleeping:
            clawd.run(.repeatForever(.animate(with: frames, timePerFrame: 1.1)))
            let spawn = SKAction.run { [weak self] in self?.spawnZ() }
            run(.repeatForever(.sequence([spawn, .wait(forDuration: 1.3)])), withKey: zzzTimerKey)

        case .wakingUp:
            clawd.run(.sequence([
                .animate(with: frames, timePerFrame: 0.5),
                .moveBy(x: 0, y: max(3, size.height * 0.25), duration: 0.15),
                .moveBy(x: 0, y: -max(3, size.height * 0.25), duration: 0.15),
            ]))

        case .talking:
            clawd.run(.repeatForever(.animate(with: frames, timePerFrame: 0.14)))
        }
    }

    private func face(towards x: CGFloat) {
        let s = abs(clawd.xScale == 0 ? 1 : clawd.xScale)
        clawd.xScale = x >= clawd.position.x ? s : -s
        mark.xScale = clawd.xScale < 0 ? -1 : 1
    }

    private func walkLoop(speed: CGFloat) {
        guard current == .walking else { return }
        let target = CGFloat.random(in: minX...max(minX + 0.1, maxX))
        let distance = abs(target - clawd.position.x)
        face(towards: target)
        let move = SKAction.moveTo(x: target, duration: TimeInterval(max(0.4, distance / speed)))
        clawd.run(.sequence([move, .wait(forDuration: 0.6, withRange: 0.8), .run { [weak self] in
            self?.walkLoop(speed: speed)
        }]), withKey: "walk")
    }

    private func panicLoop() {
        guard current == .panic else { return }
        let target = clawd.position.x < (minX + maxX) / 2 ? maxX : minX
        face(towards: target)
        let d = abs(target - clawd.position.x)
        clawd.run(.sequence([.moveTo(x: target, duration: TimeInterval(max(0.25, d / max(60, size.width / 1.5)))),
                             .run { [weak self] in self?.panicLoop() }]), withKey: "panic")
    }

    private func spawnZ() {
        let z = SKLabelNode(fontNamed: NSFont.systemFont(ofSize: 12, weight: .heavy).fontName)
        z.text = "z"
        z.fontSize = max(7, cell * 3.2)
        z.fontColor = NSColor(calibratedRed: 0.8, green: 0.82, blue: 1, alpha: 0.95)
        z.position = CGPoint(x: clawd.position.x + clawd.size.width * 0.35, y: clawd.size.height * 0.6)
        z.alpha = 0
        addChild(z)
        let rise = SKAction.group([
            .moveBy(x: cell * 3, y: max(8, size.height * 0.6), duration: 2.0),
            .sequence([.fadeIn(withDuration: 0.3), .wait(forDuration: 1.0), .fadeOut(withDuration: 0.7)]),
            .scale(to: 1.4, duration: 2.0),
        ])
        z.run(.sequence([rise, .removeFromParent()]))
    }

    /// Normalized horizontal position (0...1) — used to point the speech bubble.
    var clawdX: CGFloat { size.width > 0 ? clawd.position.x / size.width : 0.5 }
}
