import CoreGraphics
import Foundation

/// A rectangle expressed in normalized coordinates `[0, 1]` with top-left origin,
/// matching ScreenCaptureKit's `sourceRect` coordinate convention.
public struct NormalizedRect: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    /// Default League of Legends bottom-left chat box region (roughly 1% from left, 52% from top).
    public static let defaultLeagueChat = NormalizedRect(
        x: 0.01,
        y: 0.52,
        width: 0.34,
        height: 0.25
    )

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    /// Clamps coordinates into `[0, 1]` with a minimum valid size.
    public func clamped(minSize: Double = 0.02) -> NormalizedRect {
        let clampedW = min(max(width, minSize), 1.0)
        let clampedH = min(max(height, minSize), 1.0)
        let clampedX = min(max(x, 0.0), 1.0 - clampedW)
        let clampedY = min(max(y, 0.0), 1.0 - clampedH)
        return NormalizedRect(x: clampedX, y: clampedY, width: clampedW, height: clampedH)
    }

    /// Converts this normalized top-left-origin rect to a pixel/point `CGRect` within a target size (top-left origin).
    public func toTopLeftRect(in size: CGSize) -> CGRect {
        let c = clamped()
        return CGRect(
            x: floor(c.x * size.width),
            y: floor(c.y * size.height),
            width: max(1, floor(c.width * size.width)),
            height: max(1, floor(c.height * size.height))
        )
    }

    /// Creates a normalized top-left-origin rect from an AppKit bottom-left-origin `CGRect` inside a container frame.
    public static func fromBottomLeftRect(_ rect: CGRect, in containerSize: CGSize) -> NormalizedRect {
        guard containerSize.width > 0, containerSize.height > 0 else {
            return .defaultLeagueChat
        }
        let topLeftY = containerSize.height - (rect.origin.y + rect.size.height)
        return NormalizedRect(
            x: rect.origin.x / containerSize.width,
            y: topLeftY / containerSize.height,
            width: rect.size.width / containerSize.width,
            height: rect.size.height / containerSize.height
        ).clamped()
    }

    /// Converts back to an AppKit bottom-left-origin `CGRect` inside a container size.
    public func toBottomLeftRect(in containerSize: CGSize) -> CGRect {
        let c = clamped()
        let rectW = c.width * containerSize.width
        let rectH = c.height * containerSize.height
        let rectX = c.x * containerSize.width
        let rectY = containerSize.height - (c.y * containerSize.height) - rectH
        return CGRect(x: rectX, y: rectY, width: rectW, height: rectH)
    }
}
