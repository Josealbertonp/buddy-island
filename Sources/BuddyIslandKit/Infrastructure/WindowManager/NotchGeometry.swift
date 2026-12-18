import AppKit
import CoreGraphics

/// Geometry of the notch area of a screen. Pure values → unit-testable.
///
/// We never draw *inside* the camera housing: the island is a black shape that sits flush with the
/// top edge and extends left/right ("wings") and down from the notch, so it visually merges with it.
public struct NotchGeometry: Equatable, Sendable {
    public var screenFrame: CGRect
    public var hasNotch: Bool
    /// Width of the physical notch (0 on screens without one).
    public var notchWidth: CGFloat
    /// Height of the notch / menu bar.
    public var topHeight: CGFloat
    /// Horizontal center of the notch in screen coordinates.
    public var centerX: CGFloat

    public static let wing: CGFloat = 74
    public static let expandedSize = CGSize(width: 620, height: 300)

    public init(screenFrame: CGRect, hasNotch: Bool, notchWidth: CGFloat, topHeight: CGFloat, centerX: CGFloat) {
        self.screenFrame = screenFrame; self.hasNotch = hasNotch; self.notchWidth = notchWidth
        self.topHeight = topHeight; self.centerX = centerX
    }

    /// Computes geometry from the values NSScreen exposes (safe area + auxiliary top areas).
    public static func compute(screenFrame: CGRect, visibleFrame: CGRect, safeAreaTop: CGFloat,
                               auxLeft: CGRect?, auxRight: CGRect?) -> NotchGeometry {
        let menuBar = max(22, screenFrame.maxY - visibleFrame.maxY)
        if safeAreaTop > 0, let l = auxLeft, let r = auxRight {
            let width = max(0, r.minX - l.maxX)
            return NotchGeometry(screenFrame: screenFrame, hasNotch: width > 0, notchWidth: width,
                                 topHeight: safeAreaTop, centerX: (l.maxX + r.minX) / 2)
        }
        return NotchGeometry(screenFrame: screenFrame, hasNotch: false, notchWidth: 0,
                             topHeight: min(menuBar, 32), centerX: screenFrame.midX)
    }

    @MainActor
    public static func of(_ screen: NSScreen) -> NotchGeometry {
        compute(screenFrame: screen.frame, visibleFrame: screen.visibleFrame, safeAreaTop: screen.safeAreaInsets.top,
                auxLeft: screen.auxiliaryTopLeftArea, auxRight: screen.auxiliaryTopRightArea)
    }

    /// Size of the island in each presentation.
    public func size(for mode: IslandMode) -> CGSize {
        let flare = IslandShape.flare * 2
        switch mode {
        case .compact:
            let w = hasNotch ? notchWidth + Self.wing * 2 : 230
            return CGSize(width: w + flare, height: topHeight)
        case .peek:
            let w = hasNotch ? notchWidth + Self.wing * 2 + 120 : 380
            return CGSize(width: w + flare, height: topHeight + 62)
        case .expanded:
            let w = max(Self.expandedSize.width, notchWidth + Self.wing * 2 + 40)
            return CGSize(width: w + flare, height: topHeight + Self.expandedSize.height)
        }
    }

    /// The panel is large enough for the biggest presentation plus room for the shadow.
    public var panelSize: CGSize {
        let e = size(for: .expanded)
        return CGSize(width: e.width + 60, height: e.height + 40)
    }

    public var panelFrame: CGRect {
        let s = panelSize
        return CGRect(x: centerX - s.width / 2, y: screenFrame.maxY - s.height, width: s.width, height: s.height)
    }

    /// Island rect in screen coordinates (used for click-through hit testing).
    public func islandRect(for mode: IslandMode) -> CGRect {
        let s = size(for: mode)
        return CGRect(x: centerX - s.width / 2, y: screenFrame.maxY - s.height, width: s.width, height: s.height)
    }
}

public enum IslandMode: Equatable, Sendable {
    case compact, peek, expanded
}
