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

        await cache.set(source: .indonesian, text: "bantu bot", translation: "Help bot")
        #expect(await cache.count == 2)
        #expect(await cache.get(source: .thai, text: "ช่วยกลาง") == nil)
        #expect(await cache.get(source: .vietnamese, text: "giúp mid") == "Help mid")
    }

    @Test("NormalizedRect clamps bounds and converts to top-left pixel rects")
    func normalizedRectTopLeftConversion() {
        let container = CGSize(width: 2000, height: 1000)
        let outOfBounds = NormalizedRect(x: -0.2, y: 0.95, width: 0.3, height: 0.25)
        let rect = outOfBounds.toTopLeftRect(in: container)

        #expect(rect.origin.x == 0)
        #expect(rect.origin.y == 750)
        #expect(rect.width == 600)
        #expect(rect.height == 250)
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
