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
        static let captureROI = "settings.captureROI"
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
        static let ollamaEnabled = "settings.ollamaEnabled"
        static let ollamaBaseURL = "settings.ollamaBaseURL"
        static let ollamaModel = "settings.ollamaModel"
        static let useOllamaForAllLanguages = "settings.useOllamaForAllLanguages"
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

    public var captureROI: NormalizedRect {
        didSet {
            if let data = try? JSONEncoder().encode(captureROI) {
                defaults.set(data, forKey: Keys.captureROI)
            }
        }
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

    public var ollamaEnabled: Bool {
        didSet { defaults.set(ollamaEnabled, forKey: Keys.ollamaEnabled) }
    }

    public var ollamaBaseURL: String {
        didSet { defaults.set(ollamaBaseURL, forKey: Keys.ollamaBaseURL) }
    }

    public var ollamaModel: String {
        didSet { defaults.set(ollamaModel, forKey: Keys.ollamaModel) }
    }

    public var useOllamaForAllLanguages: Bool {
        didSet { defaults.set(useOllamaForAllLanguages, forKey: Keys.useOllamaForAllLanguages) }
    }

    public var roiStore: ResolutionROIStore {
        didSet {
            if let data = try? JSONEncoder().encode(roiStore) {
                defaults.set(data, forKey: Keys.roiStore)
            }
            // Keep legacy fallback synced
            captureROI = roiStore.fallbackROI
        }
    }

    /// `0` means Auto (Primary display, or whichever display League of Legends is running on).
    public var preferredCaptureDisplayID: UInt32 {
        didSet { defaults.set(Int(preferredCaptureDisplayID), forKey: Keys.preferredCaptureDisplayID) }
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
        didSet {
            if let frame = companionFrame {
                let dict: [String: Double] = [
                    "x": frame.origin.x,
                    "y": frame.origin.y,
                    "w": frame.size.width,
                    "h": frame.size.height
                ]
                defaults.set(dict, forKey: Keys.companionFrame)
            } else {
                defaults.removeObject(forKey: Keys.companionFrame)
            }
        }
    }

    public var overlayFrame: CGRect {
        didSet {
            let dict: [String: Double] = [
                "x": overlayFrame.origin.x,
                "y": overlayFrame.origin.y,
                "w": overlayFrame.size.width,
                "h": overlayFrame.size.height
            ]
            defaults.set(dict, forKey: Keys.overlayFrame)
        }
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        if let rawLang = defaults.string(forKey: Keys.sourceLanguage),
           let lang = SEALanguage(rawValue: rawLang) {
            self.sourceLanguage = lang
        } else {
            self.sourceLanguage = .auto
        }

        if let rawMode = defaults.string(forKey: Keys.captureMode),
           let mode = CaptureTargetMode(rawValue: rawMode) {
            self.captureMode = mode
        } else {
            self.captureMode = .leagueWindow
        }

        let initialCaptureROI: NormalizedRect
        if let roiData = defaults.data(forKey: Keys.captureROI),
           let decoded = try? JSONDecoder().decode(NormalizedRect.self, from: roiData) {
            initialCaptureROI = decoded.clamped()
        } else {
            initialCaptureROI = .defaultLeagueChat
        }
        self.captureROI = initialCaptureROI

        let storedFPS = defaults.double(forKey: Keys.captureFPS)
        self.captureFPS = storedFPS > 0 ? min(max(storedFPS, 1.0), 5.0) : 2.0

        let storedOpacity = defaults.object(forKey: Keys.overlayOpacity) as? Double
        self.overlayOpacity = storedOpacity ?? 0.78

        let storedFontSize = defaults.object(forKey: Keys.overlayFontSize) as? Double
        self.overlayFontSize = storedFontSize ?? 13.0

        self.showOriginalText = defaults.object(forKey: Keys.showOriginalText) as? Bool ?? true
        self.filterSystemMessages = defaults.object(forKey: Keys.filterSystemMessages) as? Bool ?? true
        self.skipEnglishMessages = defaults.object(forKey: Keys.skipEnglishMessages) as? Bool ?? true
        self.preferLowLatency = defaults.object(forKey: Keys.preferLowLatency) as? Bool ?? true

        let storedMax = defaults.integer(forKey: Keys.maxDisplayedMessages)
        self.maxDisplayedMessages = storedMax > 0 ? storedMax : 10

        self.isOverlayClickThrough = defaults.object(forKey: Keys.isOverlayClickThrough) as? Bool ?? true
        self.enhanceContrastForOCR = defaults.object(forKey: Keys.enhanceContrastForOCR) as? Bool ?? false
        self.useAppleIntelligenceForSlang = defaults.object(forKey: Keys.useAppleIntelligenceForSlang) as? Bool ?? true
        self.fallbackMalayToIndonesian = defaults.object(forKey: Keys.fallbackMalayToIndonesian) as? Bool ?? true
        self.ollamaEnabled = defaults.object(forKey: Keys.ollamaEnabled) as? Bool ?? false
        self.ollamaBaseURL = defaults.string(forKey: Keys.ollamaBaseURL) ?? "http://127.0.0.1:11434"
        self.ollamaModel = defaults.string(forKey: Keys.ollamaModel) ?? "qwen2.5:1.5b"
        self.useOllamaForAllLanguages = defaults.object(forKey: Keys.useOllamaForAllLanguages) as? Bool ?? false

        if let storeData = defaults.data(forKey: Keys.roiStore),
           let decodedStore = try? JSONDecoder().decode(ResolutionROIStore.self, from: storeData) {
            self.roiStore = decodedStore
        } else {
            self.roiStore = ResolutionROIStore(fallbackROI: initialCaptureROI)
        }

        let storedDisplayID = defaults.integer(forKey: Keys.preferredCaptureDisplayID)
        self.preferredCaptureDisplayID = storedDisplayID > 0 ? UInt32(storedDisplayID) : 0

        if let rawPresentation = defaults.string(forKey: Keys.presentationMode),
           let mode = DisplayPresentationMode(rawValue: rawPresentation) {
            self.presentationMode = mode
        } else {
            // Default to Companion Window automatically when multiple monitors are connected!
            self.presentationMode = DisplayManager.availableDisplays().count >= 2 ? .companionWindow : .floatingOverlay
        }

        self.companionAlwaysOnTop = defaults.object(forKey: Keys.companionAlwaysOnTop) as? Bool ?? true

        if let rawAppearance = defaults.string(forKey: Keys.appAppearance),
           let parsedAppearance = AppAppearance(rawValue: rawAppearance) {
            self.appAppearance = parsedAppearance
        } else {
            self.appAppearance = .system
        }

        if let cDict = defaults.dictionary(forKey: Keys.companionFrame) as? [String: Double],
           let x = cDict["x"], let y = cDict["y"],
           let w = cDict["w"], let h = cDict["h"],
           w >= 280, h >= 200 {
            self.companionFrame = CGRect(x: x, y: y, width: w, height: h)
        } else {
            self.companionFrame = nil
        }

        if let frameDict = defaults.dictionary(forKey: Keys.overlayFrame) as? [String: Double],
           let x = frameDict["x"], let y = frameDict["y"],
           let w = frameDict["w"], let h = frameDict["h"],
           w >= 160, h >= 80 {
            self.overlayFrame = CGRect(x: x, y: y, width: w, height: h)
        } else {
            self.overlayFrame = CGRect(x: 40, y: 380, width: 420, height: 220)
        }
    }
}
