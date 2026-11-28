import Foundation

/// Southeast Asian languages commonly encountered on SEA / SG / VN / TH / PH / TW League of Legends servers.
public enum SEALanguage: String, CaseIterable, Codable, Sendable, Identifiable {
    case auto
    case vietnamese
    case thai
    case indonesian
    case malay
    case tagalog
    case chineseSimplified
    case chineseTraditional
    case korean

    public var id: String { rawValue }

    /// Concrete selectable source languages (excluding `.auto`).
    public static var concreteLanguages: [SEALanguage] {
        allCases.filter { $0 != .auto }
    }

    public var displayName: String {
        switch self {
        case .auto: return "Auto-Detect (SEA)"
        case .vietnamese: return "Vietnamese"
        case .thai: return "Thai"
        case .indonesian: return "Indonesian"
        case .malay: return "Malay"
        case .tagalog: return "Tagalog / Filipino"
        case .chineseSimplified: return "Chinese (Simplified)"
        case .chineseTraditional: return "Chinese (Traditional)"
        case .korean: return "Korean"
        }
    }

    public var shortBadge: String {
        switch self {
        case .auto: return "AUTO"
        case .vietnamese: return "VI"
        case .thai: return "TH"
        case .indonesian: return "ID"
        case .malay: return "MS"
        case .tagalog: return "TL"
        case .chineseSimplified: return "ZH"
        case .chineseTraditional: return "ZH-TW"
        case .korean: return "KR"
        }
    }

    /// BCP-47 identifier used for Apple's `Translation` framework (`Locale.Language`).
    public var localeIdentifier: String? {
        switch self {
        case .auto: return nil
        case .vietnamese: return "vi"
        case .thai: return "th"
        case .indonesian: return "id"
        case .malay: return "ms"
        case .tagalog: return "tl"
        case .chineseSimplified: return "zh-Hans"
        case .chineseTraditional: return "zh-Hant"
        case .korean: return "ko"
        }
    }

    public var localeLanguage: Locale.Language? {
        guard let localeIdentifier else { return nil }
        return Locale.Language(identifier: localeIdentifier)
    }

    /// Preferred Vision OCR recognition language codes ordered by priority.
    public var ocrRecognitionLanguages: [String] {
        switch self {
        case .auto:
            return ["en-US", "vi-VT", "th-TH", "id-ID", "ms-MY", "zh-Hans", "zh-Hant", "ko-KR"]
        case .vietnamese:
            return ["vi-VT", "en-US"]
        case .thai:
            return ["th-TH", "en-US"]
        case .indonesian:
            return ["id-ID", "en-US"]
        case .malay:
            return ["ms-MY", "id-ID", "en-US"]
        case .tagalog:
            return ["en-US", "id-ID"]
        case .chineseSimplified:
            return ["zh-Hans", "en-US"]
        case .chineseTraditional:
            return ["zh-Hant", "zh-Hans", "en-US"]
        case .korean:
            return ["ko-KR", "en-US"]
        }
    }

    public static let englishTarget = Locale.Language(identifier: "en")
}
