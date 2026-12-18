import AppKit
import CoreGraphics
import SpriteKit

/// Renders the mascot's pixel-art frames into textures (crisp at any scale).
///
/// There is one mascot, Bu. It keeps its shape and animations for every AI and changes colour
/// with the AI in use (original colours for Claude).
enum MascotSprites {
    static let width = BuSprites.width, height = BuSprites.height

    /// Bu's palette with per-tool body (`b`), shade (`s`) and eye (`e`) colours.
    static func palette(for tool: AITool) -> [Character: (CGFloat, CGFloat, CGFloat, CGFloat)] {
        var p = BuSprites.palette
        // The original app icon's laptop (dark frame, green code).
        p["K"] = (0.24, 0.24, 0.26, 1); p["S"] = (0.10, 0.14, 0.12, 1)
        p["G"] = (0.45, 0.90, 0.55, 1); p["L"] = (0.62, 0.62, 0.66, 1)
        switch tool {
        case .claude:
            break
        case .codex:   // light slate ghost with green eyes
            p["b"] = (0.78, 0.83, 0.90, 1); p["s"] = (0.58, 0.64, 0.73, 1); p["e"] = (0.05, 0.55, 0.36, 1)
        case .gemini:  // blue ghost with violet shade
            p["b"] = (0.66, 0.77, 1.00, 1); p["s"] = (0.66, 0.54, 1.00, 1); p["e"] = (0.06, 0.08, 0.22, 1)
        case .cursor:  // grey ghost with bright eyes
            p["b"] = (0.60, 0.63, 0.70, 1); p["s"] = (0.44, 0.47, 0.54, 1); p["e"] = (0.98, 0.99, 1.00, 1)
        }
        return p
    }

    /// The laptop Bu types on (9×6, two screen frames), drawn as a separate prop.
    static let laptopA = [".KKKKKKK.", ".KGSGSSK.", ".KSGGSGK.", ".KGSSGGK.", ".KKKKKKK.", "LLLLLLLLL"]
    static let laptopB = [".KKKKKKK.", ".KSGSGSK.", ".KGSGSSK.", ".KSGGSGK.", ".KKKKKKK.", "LLLLLLLLL"]
    /// Column where the laptop starts and the bottom row it sits on, in Bu's 24×18 grid.
    static let laptopColumn = 18, laptopBottomRow = 16

    /// Bu's typing frames without the laptop drawn in the design (the arm stays, reaching the prop).
    static let workBody: [[String]] = BuSprites.work.map { f in
        f.map { String($0.map { "kngylm".contains($0) ? "." : $0 }) }
    }

    /// A frame with the laptop prop composited in (for the icon and the mascot sheet).
    static func withLaptop(_ grid: [String], _ laptop: [String] = laptopA) -> [String] {
        var rows = grid.map { Array($0.padding(toLength: laptopColumn + laptop[0].count, withPad: ".", startingAt: 0)) }
        let top = laptopBottomRow - laptop.count + 1
        for (dy, line) in laptop.enumerated() {
            for (dx, ch) in line.enumerated() where ch != "." { rows[top + dy][laptopColumn + dx] = ch }
        }
        return rows.map { String($0) }
    }

    /// Grids for each reaction, mapped onto Bu's four animations.
    static func grids(for state: MascotState) -> [[String]] {
        switch state {
        case .idle, .walking, .talking, .happy: BuSprites.idle
        case .jumping: [BuSprites.idle[0]]
        case .working: workBody
        case .panic: BuSprites.panic
        case .worried: [BuSprites.panic[2], BuSprites.panic[3]]     // sweat, no "!!"
        case .tired: [BuSprites.sleep[2]]
        case .sleeping: BuSprites.sleep
        case .wakingUp: [BuSprites.sleep[5], BuSprites.idle[1], BuSprites.idle[0]]
        }
    }

    @MainActor private static var cache: [String: SKTexture] = [:]

    @MainActor
    static func texture(_ grid: [String], tool: AITool = .claude) -> SKTexture {
        let key = tool.rawValue + ":" + grid.joined(separator: "|")
        if let t = cache[key] { return t }
        let t = SKTexture(cgImage: image(grid, tool: tool))
        t.filteringMode = .nearest
        cache[key] = t
        return t
    }

    static func image(_ grid: [String], tool: AITool) -> CGImage {
        let palette = palette(for: tool)
        let h = grid.count, w = grid.map(\.count).max() ?? 0
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for (y, row) in grid.enumerated() {
            for (x, ch) in row.enumerated() {
                guard let c = palette[ch] else { continue }
                ctx.setFillColor(red: c.0, green: c.1, blue: c.2, alpha: c.3)
                ctx.fill(CGRect(x: x, y: h - 1 - y, width: 1, height: 1))
            }
        }
        return ctx.makeImage()!
    }

    @MainActor
    static func frames(for state: MascotState, tool: AITool = .claude) -> [SKTexture] {
        grids(for: state).map { texture($0, tool: tool) }
    }
}
