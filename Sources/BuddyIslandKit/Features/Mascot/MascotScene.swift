import AppKit
import SpriteKit

/// SpriteKit stage where Bu lives. Purely presentational: the state machine decides *what*,
/// the scene decides *how* (frame animation, movement, props, particles).
@MainActor
final class MascotScene: SKScene {
    private let clawd = SKSpriteNode()
    private let laptop = SKSpriteNode()
    private let mark = SKLabelNode(fontNamed: NSFont.systemFont(ofSize: 12, weight: .heavy).fontName)
    private(set) var current: MascotState = .idle
    /// Which AI's colours Bu is wearing.
    private(set) var tool: AITool = .claude
    private var zzzTimerKey = "zzz"
    /// Pixel size of one sprite cell, derived from the stage height.
    private var cell: CGFloat = 2.5
    /// Sprite bottom; below 1 when the empty bottom row is pushed out of a short stage.
    private var baseY: CGFloat = 1

    override init(size: CGSize) {
        super.init(size: size)
        scaleMode = .resizeFill
        backgroundColor = .clear
        anchorPoint = .zero

        clawd.anchorPoint = CGPoint(x: 0.5, y: 0)
        clawd.texture = MascotSprites.frames(for: .idle).first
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

    /// Bu's first 3 columns are always empty, so they may go past the left edge.
    private var minX: CGFloat { clawd.size.width / 2 - 3 * cell + 2 }
    private var maxX: CGFloat { max(minX, size.width - clawd.size.width / 2 - 2 - (laptop.isHidden ? 0 : laptop.size.width + 2)) }

    private func layoutNodes(resetPosition: Bool) {
        guard size.height > 1 else { return }
        // Bu is 24×18 px; keep it crisp and leave room to float around.
        if size.height < 44 {
            // Closed island: size Bu by its body (13 of 18 rows) so it fills the wing; the rows
            // above it (only "!!" and "Z") may clip.
            // Also fit Bu + laptop across the wing (columns 3…26 → 24 columns), so nothing is cut.
            let byHeight = size.height * 0.85 / 13, byWidth = (size.width - 4) / 24
            cell = max(1.0, floor(min(byHeight, byWidth) * 4) / 4)
            baseY = 1 - cell
        } else {
            cell = min(4.0, max(1.0, floor((size.height * 0.9 / CGFloat(MascotSprites.height)) * 4) / 4))
            baseY = 1
        }
        clawd.size = CGSize(width: CGFloat(MascotSprites.width) * cell, height: CGFloat(MascotSprites.height) * cell)
        laptop.size = CGSize(width: CGFloat(MascotSprites.laptopA[0].count) * cell, height: CGFloat(MascotSprites.laptopA.count) * cell)
        mark.fontSize = max(9, cell * 4)
        mark.position = CGPoint(x: 0, y: clawd.size.height / abs(clawd.yScale == 0 ? 1 : clawd.yScale) + 1)
        if resetPosition { clawd.position = CGPoint(x: size.width / 2, y: baseY) }
        clawd.position.x = min(max(clawd.position.x, minX), maxX)
        clawd.position.y = baseY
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

    func apply(_ state: MascotState, force: Bool = false) {
        guard force || state != current else { return }
        current = state
        clawd.removeAllActions()
        laptop.removeAllActions()
        removeAction(forKey: zzzTimerKey)
        clawd.position.y = baseY
        clawd.yScale = 1
        // A state change cancels running actions, including the pop-in after a mascot swap:
        // always restore full opacity and size so the mascot never stays faded or squished.
        clawd.alpha = 1
        clawd.xScale = clawd.xScale < 0 ? -1 : 1
        clawd.zRotation = 0
        laptop.isHidden = true
        mark.isHidden = true

        let frames = MascotSprites.frames(for: state, tool: tool)
        clawd.texture = frames.first

        // Bu's own frames already draw the laptop, the "!!", sweat and the "Z"s.
        switch state {
        case .idle:
            clawd.run(.repeatForever(.animate(with: frames, timePerFrame: 0.38)))

        case .walking:
            clawd.run(.repeatForever(.animate(with: frames, timePerFrame: 0.3)))
            walkLoop(speed: max(14, size.width / 7))

        case .jumping:
            let h = max(4, size.height * 0.3)
            let jump = SKAction.sequence([
                .moveBy(x: 0, y: h, duration: 0.25), .moveBy(x: 0, y: -h, duration: 0.25),
                .wait(forDuration: 0.15),
            ])
            jump.timingMode = .easeInEaseOut
            clawd.run(.repeat(jump, count: 2))

        case .working:
            clawd.xScale = abs(clawd.xScale)   // laptop on the right
            laptop.isHidden = false
            // The laptop's left edge sits where Bu's arm ends (column 18), on Bu's bottom row.
            let offset = (CGFloat(MascotSprites.laptopColumn) - CGFloat(MascotSprites.width) / 2) * cell + laptop.size.width / 2
            clawd.position.x = min(max(clawd.position.x, minX), max(minX, size.width - offset - laptop.size.width / 2 - 2))
            laptop.position = CGPoint(x: clawd.position.x + offset,
                                      y: baseY + CGFloat(MascotSprites.height - 1 - MascotSprites.laptopBottomRow) * cell)
            clawd.run(.repeatForever(.animate(with: frames, timePerFrame: 0.22)))
            let screens = [MascotSprites.texture(MascotSprites.laptopA, tool: tool), MascotSprites.texture(MascotSprites.laptopB, tool: tool)]
            laptop.texture = screens[0]
            laptop.run(.repeatForever(.animate(with: screens, timePerFrame: 0.3)))

        case .happy:
            clawd.run(.repeatForever(.animate(with: frames, timePerFrame: 0.2)))
            let hop = SKAction.sequence([.moveBy(x: 0, y: max(3, size.height * 0.18), duration: 0.18),
                                         .moveBy(x: 0, y: -max(3, size.height * 0.18), duration: 0.18),
                                         .wait(forDuration: 0.3)])
            clawd.run(.repeatForever(hop))

        case .worried:
            clawd.run(.repeatForever(.animate(with: frames, timePerFrame: 0.45)))
            let shake = SKAction.sequence([.moveBy(x: 1, y: 0, duration: 0.05), .moveBy(x: -2, y: 0, duration: 0.1),
                                           .moveBy(x: 1, y: 0, duration: 0.05), .wait(forDuration: 1.2)])
            clawd.run(.repeatForever(shake))

        case .panic:
            clawd.run(.repeatForever(.animate(with: frames, timePerFrame: 0.12)))
            panicLoop()

        case .tired:
            clawd.run(.sequence([.wait(forDuration: 0.3), .scaleY(to: 0.94, duration: 1.2)]))

        case .sleeping:
            clawd.run(.repeatForever(.animate(with: frames, timePerFrame: 0.6)))

        case .wakingUp:
            clawd.run(.sequence([
                .animate(with: frames, timePerFrame: 0.5),
                .moveBy(x: 0, y: max(3, size.height * 0.2), duration: 0.15),
                .moveBy(x: 0, y: -max(3, size.height * 0.2), duration: 0.15),
            ]))

        case .talking:
            clawd.run(.repeatForever(.animate(with: frames, timePerFrame: 0.18)))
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
