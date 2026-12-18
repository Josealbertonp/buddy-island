import AppKit
import CoreGraphics
import SpriteKit

/// Clawd's frames as pixel-art grids, rendered to textures at runtime (crisp at any scale).
///
/// If authorized artwork is installed in `Claude Island.app/Contents/Resources/Clawd/<State>/*.png`
/// (or `~/Library/Application Support/ClaudeIsland/Clawd/<State>/`), those frames are used instead.
enum ClawdSprites {
    // Palette
    static let palette: [Character: (CGFloat, CGFloat, CGFloat, CGFloat)] = [
        "o": (0.851, 0.467, 0.341, 1),  // body (terracotta)
        "d": (0.690, 0.345, 0.235, 1),  // shade
        "e": (0.10, 0.09, 0.09, 1),     // eyes
        "w": (1, 1, 1, 1),              // eye white
        "b": (0.49, 0.77, 1.0, 1),      // sweat
        "p": (0.95, 0.62, 0.55, 1),     // blush
        "k": (0.24, 0.24, 0.26, 1),     // laptop frame
        "s": (0.10, 0.14, 0.12, 1),     // screen
        "g": (0.45, 0.90, 0.55, 1),     // code
        "l": (0.62, 0.62, 0.66, 1),     // laptop base
        "z": (0.85, 0.85, 1.0, 1),
    ]

    static let idle = [
        "..............",
        "..oooooooooo..",
        "..ooeooooeoo..",
        "..ooeooooeoo..",
        "oooooooooooooo",
        "oooooooooooooo",
        "..oooooooooo..",
        "..dddddddddd..",
        "..o.o....o.o..",
        "..o.o....o.o..",
    ]
    static let blink = replace(idle, [2: "..oooooooooo..", 3: "..ooeooooeoo.."])
        .enumerated().map { $0.offset == 3 ? "..oddooooddo.." : $0.element }
    static let lookRight = replace(idle, [2: "..oooeooooeo..", 3: "..oooeooooeo.."])
    static let walkA = replace(lookRight, [8: "..o.o....o.o..", 9: "..o......o...."])
    static let walkB = replace(lookRight, [8: "..o.o....o.o..", 9: "....o......o.."])
    static let jump = [
        "o.oooooooooo.o",
        "o.oooooooooo.o",
        "ooooeooooeoooo",
        "..ooeooooeoo..",
        "..oooooooooo..",
        "..oooooooooo..",
        "..oooooooooo..",
        "..dddddddddd..",
        "...oo....oo...",
        "..............",
    ]
    static let happy = [
        "o.oooooooooo.o",
        "o.oooooooooo.o",
        "ooooeooooeoooo",
        "..oeoeooeoeo..",
        "..oppooooppo..",
        "..oooooooooo..",
        "..oooooooooo..",
        "..dddddddddd..",
        "...oo....oo...",
        "..............",
    ]
    static let worriedA = [
        "............b.",
        "..oooooooooobb",
        "..ooeooooeoo..",
        "..ooeooooeoo..",
        "..oooooooooo..",
        ".oooooooooooo.",
        "oooooooooooooo",
        "..dddddddddd..",
        "..o.o....o.o..",
        "..o.o....o.o..",
    ]
    static let worriedB = replace(worriedA, [0: "..............", 1: "..oooooooooo.b", 2: "..ooeooooeoob."])
    static let panicA = [
        "o.oooooooooo.o",
        "o.oooooooooo.o",
        "ooowwoooowwooo",
        "..oweooooweo..",
        "..oooooooooo..",
        "..oooooooooo..",
        "..oooooooooo..",
        "..dddddddddd..",
        "..o.o....o.o..",
        "..o......o....",
    ]
    static let panicB = replace(panicA, [0: "..oooooooooo..", 1: "o.oooooooooo.o", 9: "....o......o.."])
    static let tired = [
        "..............",
        "..oooooooooo..",
        "..oooooooooo..",
        "..oddooooddo..",
        "..oeeooooeeo..",
        ".oooooooooooo.",
        "o.oooooooooo.o",
        "..dddddddddd..",
        "..o.o....o.o..",
        "..o.o....o.o..",
    ]
    static let sleepA = [
        "..............",
        "..............",
        "..............",
        "..............",
        "..............",
        ".oooooooooooo.",
        ".ooeeoooeeooo.",
        "oooooooooooooo",
        ".dddddddddddd.",
        ".o.o......o.o.",
    ]
    static let sleepB = replace(sleepA, [5: "..............", 4: "..............", 6: ".oooooooooooo.", 7: ".ooeeoooeeooo."])
        .enumerated().map { i, r in i == 5 ? "..............": r }
    static let stretch = replace(jump, [2: "oooooooooooooo", 3: "..oeeooooeeo..", 8: "..o.o....o.o..", 9: "..o.o....o.o.."])
    static let workA = replace(idle, [2: "..oooeooooeo..", 3: "..oooeooooeo..", 4: "oooooooooooooo", 5: "..oooooooooo.."])
    static let workB = replace(idle, [2: "..oooeooooeo..", 3: "..oooeooooeo..", 4: "..oooooooooo..", 5: "oooooooooooooo"])
    static let talkB = Array(idle.dropFirst()) + ["..o.o....o.o.."]

    static let laptopA = [
        ".kkkkkkk.",
        ".kgsgssk.",
        ".ksggsgk.",
        ".kgssggk.",
        ".kkkkkkk.",
        "lllllllll",
    ]
    static let laptopB = [
        ".kkkkkkk.",
        ".ksgsgsk.",
        ".kgsgssk.",
        ".ksggsgk.",
        ".kkkkkkk.",
        "lllllllll",
    ]

    private static func replace(_ base: [String], _ rows: [Int: String]) -> [String] {
        base.enumerated().map { rows[$0.offset] ?? $0.element }
    }

    // MARK: Rendering

    // MARK: Other AI mascots
    //
    // Codi (Codex), Gemi (Gemini) and Cursy (Cursor) share Clawd's skeleton, so they get every
    // animation for free; each one only swaps the palette and adds a small head accessory.

    /// Palette overrides per tool (body `o`, shade `d`, eyes `e`, blush `p`, accessory `a`/`y`).
    static func palette(for tool: AITool) -> [Character: (CGFloat, CGFloat, CGFloat, CGFloat)] {
        var p = palette
        switch tool {
        case .claude:
            break
        case .codex:   // graphite terminal-bot with glowing mint eyes and an antenna
            // Slate (not graphite) so it stays visible on the black island.
            p["o"] = (0.47, 0.51, 0.58, 1); p["d"] = (0.33, 0.36, 0.42, 1)
            p["e"] = (0.25, 0.95, 0.65, 1); p["p"] = (0.55, 0.60, 0.68, 1)
            p["a"] = (0.25, 0.95, 0.65, 1)
        case .gemini:  // blue-violet creature with a little golden star
            p["o"] = (0.36, 0.52, 0.98, 1); p["d"] = (0.55, 0.38, 0.93, 1)
            p["e"] = (0.06, 0.08, 0.22, 1); p["p"] = (0.95, 0.70, 0.95, 1)
            p["a"] = (1.0, 0.83, 0.30, 1)
        case .cursor:  // pale creature with a blinking text caret on its head
            p["o"] = (0.88, 0.89, 0.92, 1); p["d"] = (0.62, 0.63, 0.68, 1)
            p["e"] = (0.10, 0.10, 0.12, 1); p["p"] = (0.95, 0.65, 0.65, 1)
            p["a"] = (0.10, 0.10, 0.12, 1)
        }
        return p
    }

    /// Adds the tool's head accessory into empty cells of the top row(s).
    static func accessorize(_ grid: [String], for tool: AITool) -> [String] {
        guard tool != .claude, grid.count > 1 else { return grid }
        var rows = grid.map { Array($0) }
        func put(_ r: Int, _ c: Int) {
            guard r >= 0, r < rows.count, c >= 0, c < rows[r].count, rows[r][c] == "." else { return }
            rows[r][c] = "a"
        }
        // Find the first row that has body pixels; the accessory sits right above it.
        guard let top = rows.firstIndex(where: { $0.contains("o") }), top > 0 else { return grid }
        let center = (rows[top].firstIndex(of: "o")! + rows[top].lastIndex(of: "o")!) / 2
        switch tool {
        case .codex: put(top - 1, center)                          // antenna
        case .gemini: put(top - 1, center - 2); put(top - 1, center + 3) // twin stars
        case .cursor: put(top - 1, center + 1)                      // caret
        case .claude: break
        }
        return rows.map { String($0) }
    }

    @MainActor private static var cache: [String: SKTexture] = [:]

    @MainActor
    static func texture(_ grid: [String], tool: AITool = .claude) -> SKTexture {
        let grid = accessorize(grid, for: tool)
        let key = tool.rawValue + ":" + grid.joined(separator: "|")
        if let t = cache[key] { return t }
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
        let t = SKTexture(cgImage: ctx.makeImage()!)
        t.filteringMode = .nearest
        cache[key] = t
        return t
    }

    /// Frames for a state, preferring installed artwork when present.
    @MainActor
    static func frames(for state: ClawdState, tool: AITool = .claude) -> [SKTexture] {
        if tool == .claude, let custom = customFrames(folder: folderName(state)), !custom.isEmpty { return custom }
        let grids: [[String]]
        switch state {
        case .idle: grids = [idle]
        case .walking: grids = [walkA, walkB]
        case .jumping: grids = [jump]
        case .working: grids = [workA, workB]
        case .happy: grids = [happy, jump]
        case .worried: grids = [worriedA, worriedB]
        case .panic: grids = [panicA, panicB]
        case .tired: grids = [tired]
        case .sleeping: grids = [sleepA, sleepB]
        case .wakingUp: grids = [sleepA, tired, stretch, idle]
        case .talking: grids = [idle, talkB]
        }
        return grids.map { texture($0, tool: tool) }
    }

    static func folderName(_ s: ClawdState) -> String {
        switch s {
        case .wakingUp: "WakingUp"
        default: s.rawValue.prefix(1).uppercased() + s.rawValue.dropFirst()
        }
    }

    @MainActor private static var customCache: [String: [SKTexture]] = [:]

    @MainActor
    private static func customFrames(folder: String) -> [SKTexture]? {
        if let c = customCache[folder] { return c }
        var roots: [URL] = []
        if let r = Bundle.main.resourceURL { roots.append(r.appendingPathComponent("Clawd")) }
        roots.append(FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ClaudeIsland/Clawd"))
        for root in roots {
            let dir = root.appendingPathComponent(folder)
            guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { continue }
            let pngs = files.filter { $0.pathExtension.lowercased() == "png" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
            let textures = pngs.compactMap { NSImage(contentsOf: $0) }.map { img -> SKTexture in
                let t = SKTexture(image: img); t.filteringMode = .nearest; return t
            }
            if !textures.isEmpty { customCache[folder] = textures; return textures }
        }
        customCache[folder] = []
        return nil
    }
}
