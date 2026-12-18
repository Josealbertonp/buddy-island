import AppKit

/// `ClaudeIsland --mascot-sheet <out.png>`: renders every mascot in its main poses (design QA).
public enum MascotSheet {
    public static func render(to path: String) -> Bool {
        let poses: [(String, [String])] = [
            ("idle", ClawdSprites.idle), ("walk", ClawdSprites.walkA), ("work", ClawdSprites.workA),
            ("jump", ClawdSprites.jump), ("happy", ClawdSprites.happy), ("worried", ClawdSprites.worriedA),
            ("panic", ClawdSprites.panicA), ("tired", ClawdSprites.tired), ("sleep", ClawdSprites.sleepA),
        ]
        let cell: CGFloat = 9, gw: CGFloat = 14 * cell + 24, gh: CGFloat = 10 * cell + 34
        let size = CGSize(width: gw * CGFloat(poses.count) + 130, height: gh * CGFloat(AITool.allCases.count) + 10)
        let img = NSImage(size: size)
        img.lockFocus()
        NSColor.black.setFill(); CGRect(origin: .zero, size: size).fill()
        let label: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: NSColor.white]
        let small: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 10), .foregroundColor: NSColor.gray]
        for (row, tool) in AITool.allCases.enumerated() {
            let y0 = size.height - CGFloat(row + 1) * gh
            ("\(tool.mascotName)\n\(tool.shortName)" as NSString).draw(at: CGPoint(x: 12, y: y0 + gh / 2 - 14), withAttributes: label)
            let palette = ClawdSprites.palette(for: tool)
            for (col, pose) in poses.enumerated() {
                let grid = ClawdSprites.accessorize(pose.1, for: tool)
                let x0 = 130 + CGFloat(col) * gw
                for (r, line) in grid.enumerated() {
                    for (c, ch) in line.enumerated() {
                        guard let p = palette[ch] else { continue }
                        NSColor(srgbRed: p.0, green: p.1, blue: p.2, alpha: p.3).setFill()
                        CGRect(x: x0 + CGFloat(c) * cell, y: y0 + 24 + CGFloat(grid.count - 1 - r) * cell, width: cell, height: cell).fill()
                    }
                }
                (pose.0 as NSString).draw(at: CGPoint(x: x0, y: y0 + 4), withAttributes: small)
            }
        }
        img.unlockFocus()
        guard let tiff = img.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return false }
        return (try? png.write(to: URL(fileURLWithPath: path))) != nil
    }
}
