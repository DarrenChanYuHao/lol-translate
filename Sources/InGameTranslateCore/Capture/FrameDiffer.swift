import CoreGraphics
import Foundation

/// Computes a fast, low-resolution grayscale fingerprint of a `CGImage`
/// so unchanged chat-box frames skip OCR completely.
public struct FrameDiffer: Sendable {
    private let sampleWidth: Int
    private let sampleHeight: Int
    private let changeThreshold: Double
    private var lastFingerprint: [UInt8]?

    public init(
        sampleWidth: Int = 32,
        sampleHeight: Int = 16,
        changeThreshold: Double = 2.0
    ) {
        self.sampleWidth = sampleWidth
        self.sampleHeight = sampleHeight
        self.changeThreshold = changeThreshold
    }

    /// Returns `true` when the image differs significantly from the last accepted frame.
    public mutating func hasChanged(_ image: CGImage) -> Bool {
        guard let current = Self.fingerprint(of: image, width: sampleWidth, height: sampleHeight) else {
            return true
        }
        defer { lastFingerprint = current }

        guard let previous = lastFingerprint, previous.count == current.count else {
            return true
        }

        var sumAbsDiff = 0
        for i in 0..<current.count {
            sumAbsDiff += abs(Int(current[i]) - Int(previous[i]))
        }
        let mad = Double(sumAbsDiff) / Double(current.count)
        return mad >= changeThreshold
    }

    public mutating func reset() {
        lastFingerprint = nil
    }

    public static func fingerprint(of image: CGImage, width: Int, height: Int) -> [UInt8]? {
        var buffer = [UInt8](repeating: 0, count: width * height)
        let colorSpace = CGColorSpaceCreateDeviceGray()
        guard let context = CGContext(
            data: &buffer,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else {
            return nil
        }

        context.interpolationQuality = .low
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return buffer
    }
}
