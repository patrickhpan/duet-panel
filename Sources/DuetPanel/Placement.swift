import CoreGraphics
import Foundation

/// Carries a window's position from one display to another by working out which
/// edge it's anchored to and keeping that margin.
///
/// On each axis the window counts as centered if its center is within
/// `centerTolerance` of the display's center; otherwise it's anchored to the
/// nearer edge. So a panel 24pt from the top-right corner of a laptop screen
/// lands 24pt from the top-right corner of a wider external display.
enum Placement {
    enum Anchor: Equatable { case leading, center, trailing }

    /// Fraction of the display's size, but never less than `minCenterTolerance` points.
    static let centerTolerance: CGFloat = 0.05
    static let minCenterTolerance: CGFloat = 40

    static func anchor(min: CGFloat, max: CGFloat, in lo: CGFloat, _ hi: CGFloat) -> Anchor {
        let span = hi - lo
        let offset = (min + max) / 2 - (lo + hi) / 2
        if abs(offset) <= Swift.max(minCenterTolerance, span * centerTolerance) { return .center }
        return (min - lo) <= (hi - max) ? .leading : .trailing
    }

    /// New origin on one axis for a window of `size` (already clamped to fit).
    private static func carry(min: CGFloat, max: CGFloat, size: CGFloat,
                              from: (CGFloat, CGFloat), to: (CGFloat, CGFloat)) -> CGFloat {
        let origin: CGFloat
        switch anchor(min: min, max: max, in: from.0, from.1) {
        case .leading:
            origin = to.0 + (min - from.0)
        case .trailing:
            origin = to.1 - (from.1 - max) - size
        case .center:
            let offset = (min + max) / 2 - (from.0 + from.1) / 2
            origin = (to.0 + to.1) / 2 + offset - size / 2
        }
        // Keep it fully on the target display.
        return Swift.min(Swift.max(origin, to.0), to.1 - size).rounded()
    }

    /// `frame` on display `from` (visible frame), moved to display `to` (visible frame).
    static func move(_ frame: NSRect, from: NSRect, to: NSRect) -> NSRect {
        let width = Swift.min(frame.width, to.width)
        let height = Swift.min(frame.height, to.height)
        let x = carry(min: frame.minX, max: frame.maxX, size: width,
                      from: (from.minX, from.maxX), to: (to.minX, to.maxX))
        // AppKit's y grows upward, so "leading" here is the bottom edge and "trailing" the top.
        let y = carry(min: frame.minY, max: frame.maxY, size: height,
                      from: (from.minY, from.maxY), to: (to.minY, to.maxY))
        return NSRect(x: x, y: y, width: width, height: height)
    }
}
