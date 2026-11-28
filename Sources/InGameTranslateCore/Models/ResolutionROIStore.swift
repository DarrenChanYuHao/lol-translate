import CoreGraphics
import Foundation

/// Stores separate calibrated chat-box ROIs per display/window resolution (e.g. `"2560x1440"`, `"1920x1080"`),
/// so switching between an external monitor and a MacBook screen automatically restores the right chat region.
public struct ResolutionROIStore: Codable, Equatable, Sendable {
    public var roisByResolution: [String: NormalizedRect]
    public var fallbackROI: NormalizedRect

    public init(
        roisByResolution: [String: NormalizedRect] = [:],
        fallbackROI: NormalizedRect = .defaultLeagueChat
    ) {
        self.roisByResolution = roisByResolution
        self.fallbackROI = fallbackROI.clamped()
    }

    public static func resolutionKey(for size: CGSize) -> String {
        let w = max(1, Int(round(size.width)))
        let h = max(1, Int(round(size.height)))
        return "\(w)x\(h)"
    }

    /// Returns the calibrated ROI for `size` if one has been saved, otherwise `fallbackROI`.
    public func roi(for size: CGSize) -> NormalizedRect {
        guard size.width > 0, size.height > 0 else { return fallbackROI.clamped() }
        let key = Self.resolutionKey(for: size)
        return (roisByResolution[key] ?? fallbackROI).clamped()
    }

    /// Saves `roi` for the given resolution and also updates `fallbackROI`.
    public mutating func setROI(_ roi: NormalizedRect, for size: CGSize) {
        let clamped = roi.clamped()
        if size.width > 0, size.height > 0 {
            let key = Self.resolutionKey(for: size)
            roisByResolution[key] = clamped
        }
        fallbackROI = clamped
    }

    public func hasSavedROI(for size: CGSize) -> Bool {
        guard size.width > 0, size.height > 0 else { return false }
        return roisByResolution[Self.resolutionKey(for: size)] != nil
    }

    public mutating func removeROI(forKey key: String) {
        roisByResolution.removeValue(forKey: key)
    }

    public var sortedSavedKeys: [String] {
        roisByResolution.keys.sorted()
    }
}
