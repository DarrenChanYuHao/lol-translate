import CoreGraphics
import Foundation
import Testing
@testable import InGameTranslateCore

@Suite("FrameDiffer, TranslationCache & NormalizedRect")
struct FrameDifferAndCacheTests {
    @Test("FrameDiffer skips identical frames and accepts changed frames")
    func frameDifferBehavior() throws {
        let dark = try makeSolidImage(gray: 20)
        let sameDark = try makeSolidImage(gray: 20)
        let bright = try makeSolidImage(gray: 210)

        var differ = FrameDiffer(sampleWidth: 16, sampleHeight: 8, changeThreshold: 2.0)
        #expect(differ.hasChanged(dark) == true)
        #expect(differ.hasChanged(sameDark) == false)
        #expect(differ.hasChanged(bright) == true)
    }

    @Test("TranslationCache stores, normalizes, and evicts LRU entries")
    func cacheBehavior() async {
        let cache = TranslationCache(capacity: 2)
        await cache.set(source: .vietnamese, text: "Giúp Mid", translation: "Help mid")
        await cache.set(source: .thai, text: "ช่วยกลาง", translation: "Help mid")

        let hit = await cache.get(source: .vietnamese, text: "  giúp mid  ")
        #expect(hit == "Help mid")

        // Adding a third item should evict Thai (least recently used since Vietnamese was just read)
        await cache.set(source: .indonesian, text: "bantu bot", translation: "Help bot")
        #expect(await cache.count == 2)
        #expect(await cache.get(source: .thai, text: "ช่วยกลาง") == nil)
        #expect(await cache.get(source: .vietnamese, text: "giúp mid") == "Help mid")
    }

    @Test("NormalizedRect round-trips between top-left and bottom-left AppKit coordinates")
    func normalizedRectRoundTrip() {
        let container = CGSize(width: 1920, height: 1080)
        let original = NormalizedRect(x: 0.1, y: 0.5, width: 0.3, height: 0.25)

        let bottomLeft = original.toBottomLeftRect(in: container)
        let roundTripped = NormalizedRect.fromBottomLeftRect(bottomLeft, in: container)

        #expect(abs(roundTripped.x - original.x) < 0.001)
        #expect(abs(roundTripped.y - original.y) < 0.001)
        #expect(abs(roundTripped.width - original.width) < 0.001)
        #expect(abs(roundTripped.height - original.height) < 0.001)
    }

    private func makeSolidImage(gray: UInt8) throws -> CGImage {
        let width = 32
        let height = 16
        var pixels = [UInt8](repeating: gray, count: width * height)
        let colorSpace = CGColorSpaceCreateDeviceGray()
        let context = try #require(
            CGContext(
                data: &pixels,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            )
        )
        return try #require(context.makeImage())
    }
}
