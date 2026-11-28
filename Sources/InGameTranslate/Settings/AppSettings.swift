import AppKit
import CoreGraphics
import Foundation
import InGameTranslateCore
import Observation
import SwiftUI

public enum AppAppearance: String, CaseIterable, Codable, Identifiable, Sendable {
    case system
    case light
    case dark

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .system: return "Match macOS"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }

    public var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    @MainActor
    public var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

public enum DisplayPresentationMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case floatingOverlay
    case companionWindow

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .floatingOverlay: return "Floating Overlay (Same Screen)"
        case .companionWindow: return "Companion Window (2nd Monitor / Fullscreen)"
        }
    }

    public var subtitle: String {
        switch self {
        case .floatingOverlay:
            return "Translucent click-through HUD floating on top of League (best for single-monitor Borderless mode)."
        case .companionWindow:
            return "Dedicated scrollable chat window for your second monitor — works seamlessly with Fullscreen League."
        }
    }
}

public enum CaptureTargetMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case leagueWindow
    case screenRegion

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .leagueWindow: return "League of Legends Window"
        case .screenRegion: return "Screen Region (Any App / Test)"
        }
    }

    public var subtitle: String {
        switch self {
        case .leagueWindow:
            return "Captures only the League of Legends game window using your calibrated chat region."
        case .screenRegion:
            return "Captures your calibrated region on the main display (excludes this app's overlay). Great for testing."
        }
    }
}

@MainActor
@Observable
public final class AppSettings {
    private enum Keys {
        static let sourceLanguage = "settings.sourceLanguage"
        static let captureMode = "settings.captureMode"
        static let legacyCaptureROI = "settings.captureROI"
        static let captureFPS = "settings.captureFPS"
        static let overlayOpacity = "settings.overlayOpacity"
        static let overlayFontSize = "settings.overlayFontSize"
        static let showOriginalText = "settings.showOriginalText"
        static let filterSystemMessages = "settings.filterSystemMessages"
        static let skipEnglishMessages = "settings.skipEnglishMessages"
        static let preferLowLatency = "settings.preferLowLatency"
        static let maxDisplayedMessages = "settings.maxDisplayedMessages"
        static let isOverlayClickThrough = "settings.isOverlayClickThrough"
        static let overlayFrame = "settings.overlayFrame"
        static let enhanceContrastForOCR = "settings.enhanceContrastForOCR"
        static let useAppleIntelligenceForSlang = "settings.useAppleIntelligenceForSlang"
        static let fallbackMalayToIndonesian = "settings.fallbackMalayToIndonesian"
        static let mlxModelID = "settings.mlxModelID"
        static let useMLXForAllLanguages = "settings.useMLXForAllLanguages"
        static let roiStore = "settings.roiStore"
        static let preferredCaptureDisplayID = "settings.preferredCaptureDisplayID"
        static let presentationMode = "settings.presentationMode"
        static let companionAlwaysOnTop = "settings.companionAlwaysOnTop"
        static let companionFrame = "settings.companionFrame"
        static let appAppearance = "settings.appAppearance"
    }

    private let defaults: UserDefaults

    public var sourceLanguage: SEALanguage {
        didSet { defaults.set(sourceLanguage.rawValue, forKey: Keys.sourceLanguage) }
    }

    public var captureMode: CaptureTargetMode {
        didSet { defaults.set(captureMode.rawValue, forKey: Keys.captureMode) }
    }

    public var captureFPS: Double {
        didSet { defaults.set(captureFPS, forKey: Keys.captureFPS) }
    }

    public var overlayOpacity: Double {
        didSet { defaults.set(overlayOpacity, forKey: Keys.overlayOpacity) }
    }

    public var overlayFontSize: Double {
        didSet { defaults.set(overlayFontSize, forKey: Keys.overlayFontSize) }
    }

    public var showOriginalText: Bool {
        didSet { defaults.set(showOriginalText, forKey: Keys.showOriginalText) }
    }

    public var filterSystemMessages: Bool {
        didSet { defaults.set(filterSystemMessages, forKey: Keys.filterSystemMessages) }
    }

    public var skipEnglishMessages: Bool {
        didSet { defaults.set(skipEnglishMessages, forKey: Keys.skipEnglishMessages) }
    }

    public var preferLowLatency: Bool {
        didSet { defaults.set(preferLowLatency, forKey: Keys.preferLowLatency) }
    }

    public var maxDisplayedMessages: Int {
        didSet { defaults.set(maxDisplayedMessages, forKey: Keys.maxDisplayedMessages) }
    }

    public var isOverlayClickThrough: Bool {
        didSet { defaults.set(isOverlayClickThrough, forKey: Keys.isOverlayClickThrough) }
    }

    public var enhanceContrastForOCR: Bool {
        didSet { defaults.set(enhanceContrastForOCR, forKey: Keys.enhanceContrastForOCR) }
    }

    public var useAppleIntelligenceForSlang: Bool {
        didSet { defaults.set(useAppleIntelligenceForSlang, forKey: Keys.useAppleIntelligenceForSlang) }
    }

    public var fallbackMalayToIndonesian: Bool {
        didSet { defaults.set(fallbackMalayToIndonesian, forKey: Keys.fallbackMalayToIndonesian) }
    }

    public var mlxModel: MLXModelPreset {
        didSet { defaults.set(mlxModel.rawValue, forKey: Keys.mlxModelID) }
    }

    public var useMLXForAllLanguages: Bool {
        didSet { defaults.set(useMLXForAllLanguages, forKey: Keys.useMLXForAllLanguages) }
    }

    public var roiStore: ResolutionROIStore {
        didSet { defaults.setCodable(roiStore, forKey: Keys.roiStore) }
    }

    /// `nil` means Auto (Primary display, or whichever display League of Legends is running on).
    public var preferredCaptureDisplayID: CGDirectDisplayID? {
        didSet { defaults.set(Int(preferredCaptureDisplayID ?? 0), forKey: Keys.preferredCaptureDisplayID) }
    }

    public var presentationMode: DisplayPresentationMode {
        didSet { defaults.set(presentationMode.rawValue, forKey: Keys.presentationMode) }
    }

    public var companionAlwaysOnTop: Bool {
        didSet { defaults.set(companionAlwaysOnTop, forKey: Keys.companionAlwaysOnTop) }
    }

    public var appAppearance: AppAppearance {
        didSet { defaults.set(appAppearance.rawValue, forKey: Keys.appAppearance) }
    }

    public var companionFrame: CGRect? {
        didSet { defaults.setRect(companionFrame, forKey: Keys.companionFrame) }
    }

    public var overlayFrame: CGRect {
        didSet { defaults.setRect(overlayFrame, forKey: Keys.overlayFrame) }
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        self.sourceLanguage = defaults.enumValue(forKey: Keys.sourceLanguage, default: .auto)
        self.captureMode = defaults.enumValue(forKey: Keys.captureMode, default: .leagueWindow)

        let storedFPS = defaults.double(forKey: Keys.captureFPS)
        self.captureFPS = storedFPS > 0 ? min(max(storedFPS, 1.0), 5.0) : 2.0

        self.overlayOpacity = defaults.doubleValue(forKey: Keys.overlayOpacity, default: 0.78)
        self.overlayFontSize = defaults.doubleValue(forKey: Keys.overlayFontSize, default: 13.0)
        self.showOriginalText = defaults.boolValue(forKey: Keys.showOriginalText, default: true)
        self.filterSystemMessages = defaults.boolValue(forKey: Keys.filterSystemMessages, default: true)
        self.skipEnglishMessages = defaults.boolValue(forKey: Keys.skipEnglishMessages, default: true)
        self.preferLowLatency = defaults.boolValue(forKey: Keys.preferLowLatency, default: true)

        let storedMax = defaults.integer(forKey: Keys.maxDisplayedMessages)
        self.maxDisplayedMessages = storedMax > 0 ? storedMax : 10

        self.isOverlayClickThrough = defaults.boolValue(forKey: Keys.isOverlayClickThrough, default: true)
        self.enhanceContrastForOCR = defaults.boolValue(forKey: Keys.enhanceContrastForOCR, default: false)
        self.useAppleIntelligenceForSlang = defaults.boolValue(forKey: Keys.useAppleIntelligenceForSlang, default: true)
        self.fallbackMalayToIndonesian = defaults.boolValue(forKey: Keys.fallbackMalayToIndonesian, default: true)
        self.mlxModel = defaults.enumValue(forKey: Keys.mlxModelID, default: .hymt18B)
        self.useMLXForAllLanguages = defaults.boolValue(forKey: Keys.useMLXForAllLanguages, default: false)

        if let decodedStore: ResolutionROIStore = defaults.codableValue(forKey: Keys.roiStore) {
            self.roiStore = decodedStore
        } else {
            let migratedFallback: NormalizedRect = defaults.codableValue(forKey: Keys.legacyCaptureROI) ?? .defaultLeagueChat
            self.roiStore = ResolutionROIStore(fallbackROI: migratedFallback.clamped())
        }

        let storedDisplayID = defaults.integer(forKey: Keys.preferredCaptureDisplayID)
        self.preferredCaptureDisplayID = storedDisplayID > 0 ? CGDirectDisplayID(storedDisplayID) : nil

        let defaultPresentation: DisplayPresentationMode = DisplayManager.availableDisplays().count >= 2
            ? .companionWindow
            : .floatingOverlay
        self.presentationMode = defaults.enumValue(forKey: Keys.presentationMode, default: defaultPresentation)
        self.companionAlwaysOnTop = defaults.boolValue(forKey: Keys.companionAlwaysOnTop, default: true)
        self.appAppearance = defaults.enumValue(forKey: Keys.appAppearance, default: .system)
        self.companionFrame = defaults.rectValue(forKey: Keys.companionFrame, minWidth: 280, minHeight: 200)
        self.overlayFrame = defaults.rectValue(forKey: Keys.overlayFrame, minWidth: 160, minHeight: 80)
            ?? CGRect(x: 40, y: 380, width: 420, height: 220)
    }
}

private extension UserDefaults {
    func boolValue(forKey key: String, default fallback: Bool) -> Bool {
        object(forKey: key) as? Bool ?? fallback
    }

    func doubleValue(forKey key: String, default fallback: Double) -> Double {
        object(forKey: key) as? Double ?? fallback
    }

    func enumValue<T: RawRepresentable>(forKey key: String, default fallback: T) -> T where T.RawValue == String {
        string(forKey: key).flatMap(T.init(rawValue:)) ?? fallback
    }

    func codableValue<T: Decodable>(forKey key: String) -> T? {
        guard let data = data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    func setCodable<T: Encodable>(_ value: T, forKey key: String) {
        if let data = try? JSONEncoder().encode(value) {
            set(data, forKey: key)
        }
    }

    func rectValue(forKey key: String, minWidth: Double, minHeight: Double) -> CGRect? {
        guard let dict = dictionary(forKey: key) as? [String: Double],
              let x = dict["x"], let y = dict["y"],
              let w = dict["w"], let h = dict["h"],
              w >= minWidth, h >= minHeight
        else {
            return nil
        }
        return CGRect(x: x, y: y, width: w, height: h)
    }

    func setRect(_ rect: CGRect?, forKey key: String) {
        guard let rect else {
            removeObject(forKey: key)
            return
        }
        set(
            ["x": rect.origin.x, "y": rect.origin.y, "w": rect.size.width, "h": rect.size.height],
            forKey: key
        )
    }
}
