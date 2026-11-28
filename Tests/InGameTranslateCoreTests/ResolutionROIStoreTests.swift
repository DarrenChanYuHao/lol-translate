import CoreGraphics
import Testing
@testable import InGameTranslateCore

@Suite("ResolutionROIStore")
struct ResolutionROIStoreTests {
    @Test("Stores and retrieves distinct ROIs per display resolution")
    func perResolutionROIs() {
        var store = ResolutionROIStore()
        let qhd = CGSize(width: 2560, height: 1440)
        let fhd = CGSize(width: 1920, height: 1080)
        let macbook = CGSize(width: 1512, height: 982)

        let qhdROI = NormalizedRect(x: 0.01, y: 0.55, width: 0.30, height: 0.22)
        let fhdROI = NormalizedRect(x: 0.02, y: 0.50, width: 0.36, height: 0.28)

        store.setROI(qhdROI, for: qhd)
        store.setROI(fhdROI, for: fhd)

        #expect(store.roi(for: qhd) == qhdROI)
        #expect(store.roi(for: fhd) == fhdROI)
        #expect(store.hasSavedROI(for: qhd) == true)
        #expect(store.hasSavedROI(for: macbook) == false)
        // Uncalibrated resolution falls back to most recent ROI
        #expect(store.roi(for: macbook) == fhdROI)
        #expect(store.sortedSavedKeys == ["1920x1080", "2560x1440"])
    }
}
