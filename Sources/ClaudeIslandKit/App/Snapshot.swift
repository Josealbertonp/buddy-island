import AppKit
import SpriteKit

/// Renders a view hierarchy to PNG, compositing SpriteKit views (which don't draw via cacheDisplay).
@MainActor
enum Snapshot {
    /// `desktopBackground` paints a dark wallpaper-like gradient behind transparent areas (for README shots).
    static func write(view: NSView, to path: String, desktopBackground: Bool = false) {
        let bounds = view.bounds
        guard let rep = view.bitmapImageRepForCachingDisplay(in: bounds) else { return }
        view.cacheDisplay(in: bounds, to: rep)
        let image = NSImage(size: bounds.size)
        image.lockFocus()
        if desktopBackground {
            NSGradient(colors: [NSColor(calibratedRed: 0.16, green: 0.12, blue: 0.22, alpha: 1),
                                NSColor(calibratedRed: 0.05, green: 0.06, blue: 0.10, alpha: 1)])?
                .draw(in: CGRect(origin: .zero, size: bounds.size), angle: -90)
        }
        rep.draw(in: CGRect(origin: .zero, size: bounds.size), from: .zero, operation: .sourceOver, fraction: 1,
                 respectFlipped: true, hints: nil)
        for sk in allSKViews(in: view) {
            guard let scene = sk.scene, let tex = sk.texture(from: scene) else { continue }
            let cg = tex.cgImage()
            let frame = sk.convert(sk.bounds, to: view)
            let flipped = view.isFlipped ? CGRect(x: frame.minX, y: bounds.height - frame.maxY, width: frame.width, height: frame.height) : frame
            NSGraphicsContext.current?.cgContext.draw(cg, in: flipped)
        }
        image.unlockFocus()
        guard let tiff = image.tiffRepresentation, let bmp = NSBitmapImageRep(data: tiff),
              let png = bmp.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: URL(fileURLWithPath: path))
    }

    private static func allSKViews(in v: NSView) -> [SKView] {
        (v as? SKView).map { [$0] } ?? [] + v.subviews.flatMap(allSKViews)
    }
}
