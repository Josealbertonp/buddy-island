import AppKit
import SpriteKit

/// Renders a view hierarchy to PNG, compositing SpriteKit views (which don't draw via cacheDisplay).
@MainActor
enum Snapshot {
    /// `desktopBackground` paints a dark wallpaper-like gradient behind transparent areas (for README shots).
    static func write(view: NSView, to path: String, desktopBackground: Bool = false) {
        guard let image = render(view: view, desktopBackground: desktopBackground) else { return }
        save(image, to: path)
    }

    /// Renders the view (plus SpriteKit layers) into an image; transparent where nothing is drawn.
    static func render(view: NSView, desktopBackground: Bool = false) -> NSImage? {
        let bounds = view.bounds
        guard let rep = view.bitmapImageRepForCachingDisplay(in: bounds) else { return nil }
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
        return image
    }

    static func save(_ image: NSImage, to path: String) {
        guard let tiff = image.tiffRepresentation, let bmp = NSBitmapImageRep(data: tiff),
              let png = bmp.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: URL(fileURLWithPath: path))
    }

    // MARK: Illustrative "hero" image: top of a MacBook screen with the menu bar and the island

    /// Draws a MacBook-style screen top (bezel, wallpaper, menu bar) and composites the real island.
    static func writeHero(view: NSView, geometry g: NotchGeometry, height: CGFloat, to path: String) {
        guard let island = render(view: view) else { return }
        let bezel: CGFloat = 18
        let screenW = g.screenFrame.width
        let canvas = CGSize(width: screenW + bezel * 2, height: height + bezel)
        let image = NSImage(size: canvas)
        image.lockFocus()
        defer { image.unlockFocus(); save(image, to: path) }

        // Aluminium-dark lid with rounded top corners.
        NSColor(calibratedWhite: 0.07, alpha: 1).setFill()
        NSBezierPath(roundedRect: CGRect(origin: .zero, size: canvas), xRadius: 26, yRadius: 26).fill()
        CGRect(x: 0, y: 0, width: canvas.width, height: canvas.height / 2).fill()

        // Screen with a wallpaper-like gradient and soft light blobs.
        let screen = CGRect(x: bezel, y: 0, width: screenW, height: height)
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: screen, xRadius: 12, yRadius: 12).addClip()
        CGRect(x: screen.minX, y: 0, width: screen.width, height: 20).clip()   // square bottom
        NSGraphicsContext.restoreGraphicsState()
        NSGraphicsContext.saveGraphicsState()
        let clip = NSBezierPath(roundedRect: screen.insetBy(dx: 0, dy: -12).offsetBy(dx: 0, dy: -12), xRadius: 12, yRadius: 12)
        clip.addClip()
        NSGradient(colors: [NSColor(calibratedRed: 0.20, green: 0.10, blue: 0.36, alpha: 1),
                            NSColor(calibratedRed: 0.55, green: 0.22, blue: 0.40, alpha: 1),
                            NSColor(calibratedRed: 0.93, green: 0.50, blue: 0.33, alpha: 1)])?
            .draw(in: screen, angle: -25)
        for (c, r, col) in [(CGPoint(x: screen.minX + screenW * 0.18, y: height * 0.15), screenW * 0.22, NSColor(calibratedRed: 1, green: 0.6, blue: 0.3, alpha: 0.25)),
                            (CGPoint(x: screen.minX + screenW * 0.82, y: height * 0.35), screenW * 0.25, NSColor(calibratedRed: 0.4, green: 0.3, blue: 0.9, alpha: 0.25))] {
            NSGradient(starting: col, ending: col.withAlphaComponent(0))?
                .draw(fromCenter: c, radius: 0, toCenter: c, radius: r, options: [])
        }

        // Menu bar (translucent, like macOS over a colourful wallpaper).
        let barH = g.topHeight
        let bar = CGRect(x: screen.minX, y: height - barH, width: screenW, height: barH)
        NSColor(calibratedWhite: 0, alpha: 0.22).setFill(); bar.fill()
        let textY = bar.minY + (barH - 17) / 2
        let bold: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13.5, weight: .bold), .foregroundColor: NSColor.white]
        let regular: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13.5, weight: .medium), .foregroundColor: NSColor.white]
        var x = screen.minX + 20
        drawSymbol("apple.logo", at: CGPoint(x: x, y: bar.midY), size: 15); x += 34
        ("Warp" as NSString).draw(at: CGPoint(x: x, y: textY), withAttributes: bold)
        x += ("Warp" as NSString).size(withAttributes: bold).width + 22
        let pt = L10n.isPortuguese   // mimic the macOS menu bar in the current UI language
        for item in pt ? ["Arquivo", "Editar", "Visualizar", "Aba", "Janela", "Ajuda"]
                       : ["File", "Edit", "View", "Tab", "Window", "Help"] {
            (item as NSString).draw(at: CGPoint(x: x, y: textY), withAttributes: regular)
            x += (item as NSString).size(withAttributes: regular).width + 20
        }
        var rx = screen.maxX - 20
        let clock = (pt ? "qui 18 de dez  10:42" : "Thu Dec 18  10:42") as NSString
        rx -= clock.size(withAttributes: regular).width
        clock.draw(at: CGPoint(x: rx, y: textY), withAttributes: regular)
        for sym in ["switch.2", "magnifyingglass", "wifi", "battery.75percent", "sparkle"] {
            rx -= 34
            drawSymbol(sym, at: CGPoint(x: rx + 10, y: bar.midY), size: 15)
        }

        // The real island, centred on the notch.
        let islandX = screen.minX + (g.centerX - g.screenFrame.minX) - island.size.width / 2
        island.draw(in: CGRect(x: islandX, y: height - island.size.height, width: island.size.width, height: island.size.height))
        NSGraphicsContext.restoreGraphicsState()
    }

    private static func drawSymbol(_ name: String, at center: CGPoint, size: CGFloat) {
        let config = NSImage.SymbolConfiguration(pointSize: size, weight: .semibold)
            .applying(.init(paletteColors: [.white]))
        guard let img = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config) else { return }
        img.draw(in: CGRect(x: center.x - img.size.width / 2, y: center.y - img.size.height / 2,
                            width: img.size.width, height: img.size.height))
    }

    private static func allSKViews(in v: NSView) -> [SKView] {
        (v as? SKView).map { [$0] } ?? [] + v.subviews.flatMap(allSKViews)
    }
}
