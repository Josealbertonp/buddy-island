import AppKit
import CoreGraphics

/// Renders the fallback app icon (pixel Clawd at a laptop on a black island), used when no
/// `Resources/AppIcon.png` artwork is provided. `ClaudeIsland --render-icon <out.png>`.
public enum IconRenderer {
    public static func render(to path: String, size: Int = 1024) -> Bool {
        let s = CGFloat(size)
        guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        // macOS icon grid: rounded square with margin.
        let inset = s * 0.1
        let tile = CGRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
        let tilePath = CGPath(roundedRect: tile, cornerWidth: s * 0.18, cornerHeight: s * 0.18, transform: nil)
        ctx.addPath(tilePath)
        ctx.setFillColor(CGColor(red: 0.05, green: 0.05, blue: 0.06, alpha: 1))
        ctx.fillPath()

        // Island with warm rim glow.
        let island = CGRect(x: tile.minX + s * 0.08, y: tile.minY + s * 0.16, width: tile.width - s * 0.16, height: s * 0.2)
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: s * 0.05, color: CGColor(red: 0.95, green: 0.5, blue: 0.25, alpha: 0.8))
        ctx.addPath(CGPath(roundedRect: island, cornerWidth: island.height / 2, cornerHeight: island.height / 2, transform: nil))
        ctx.setFillColor(CGColor(red: 0.02, green: 0.02, blue: 0.02, alpha: 1))
        ctx.fillPath()
        ctx.restoreGState()

        // Pixel sprites.
        func draw(_ grid: [String], originX: CGFloat, baseY: CGFloat, cell: CGFloat) {
            let h = grid.count
            for (row, line) in grid.enumerated() {
                for (col, ch) in line.enumerated() {
                    guard let c = ClawdSprites.palette[ch] else { continue }
                    ctx.setFillColor(CGColor(red: c.0, green: c.1, blue: c.2, alpha: c.3))
                    ctx.fill(CGRect(x: originX + CGFloat(col) * cell, y: baseY + CGFloat(h - 1 - row) * cell, width: cell + 0.5, height: cell + 0.5))
                }
            }
        }
        let cell = s * 0.034
        let baseY = island.maxY - cell * 0.5
        draw(ClawdSprites.lookRight, originX: tile.midX - cell * 11, baseY: baseY, cell: cell)
        draw(ClawdSprites.laptopA, originX: tile.midX + cell * 3.2, baseY: baseY, cell: cell * 0.9)

        // Sparkle.
        ctx.setFillColor(CGColor(red: 0.95, green: 0.55, blue: 0.3, alpha: 1))
        let c = CGPoint(x: tile.maxX - s * 0.17, y: tile.maxY - s * 0.2), r = s * 0.05
        ctx.move(to: CGPoint(x: c.x, y: c.y + r))
        ctx.addQuadCurve(to: CGPoint(x: c.x + r, y: c.y), control: c)
        ctx.addQuadCurve(to: CGPoint(x: c.x, y: c.y - r), control: c)
        ctx.addQuadCurve(to: CGPoint(x: c.x - r, y: c.y), control: c)
        ctx.addQuadCurve(to: CGPoint(x: c.x, y: c.y + r), control: c)
        ctx.fillPath()

        guard let img = ctx.makeImage() else { return false }
        let rep = NSBitmapImageRep(cgImage: img)
        guard let data = rep.representation(using: .png, properties: [:]) else { return false }
        return (try? data.write(to: URL(fileURLWithPath: path))) != nil
    }
}
