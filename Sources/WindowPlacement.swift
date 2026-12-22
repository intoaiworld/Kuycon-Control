import Foundation
import CoreGraphics

/// All arguments use AppKit screen coordinates in points, with +Y upwards.
/// Only use the menu item's horizontal position. Its backing window may be
/// outside the physical display during menu bar transitions or on reopen.
enum WindowPlacement {
    static let margin: CGFloat = 8

    static func frame(screen: CGRect, visible: CGRect, menuHeight: CGFloat,
                      anchorX: CGFloat, content: CGSize) -> CGRect? {
        let safe = screen.intersection(visible)
        guard !safe.isNull, !safe.isEmpty, content.width > 0, content.height > 0 else { return nil }
        let top = floor(min(safe.maxY, screen.maxY - max(0, menuHeight)) - margin)
        let bottom = ceil(safe.minY + margin)
        let left = ceil(safe.minX + margin), right = floor(safe.maxX - margin)
        guard top > bottom, right > left else { return nil }
        let w = min(ceil(content.width), right - left)
        let h = min(ceil(content.height), top - bottom)
        let center = anchorX.isFinite ? anchorX : right
        let x = min(max(round(center - w / 2), left), right - w)
        return CGRect(x: x, y: top - h, width: w, height: h)
    }
}
