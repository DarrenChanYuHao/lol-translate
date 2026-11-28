import Foundation

public enum LanguagePackStatus: Equatable, Sendable {
    case checking
    case installed
    case downloadable
    case unsupported

    public var label: String {
        switch self {
        case .checking: return "Checking…"
        case .installed: return "Installed"
        case .downloadable: return "Not Downloaded"
        case .unsupported: return "Unsupported on this macOS"
        }
    }
}

public enum TranslationRoute: Equatable, Sendable {
    case mlx(modelID: String, isGlobalOverride: Bool)
    case appleIntelligence(packStatus: LanguagePackStatus)
    case applePack(effectiveLanguage: SEALanguage, status: LanguagePackStatus)
    case needsMLXSetup(SEALanguage)
}

public struct TranslationCapabilities: Equatable, Sendable {
    public let mlxReady: Bool
    public let mlxModelID: String
    public let appleIntelligenceSupported: Set<SEALanguage>
    public let packStatuses: [SEALanguage: LanguagePackStatus]

    public init(
        mlxReady: Bool,
        mlxModelID: String,
        appleIntelligenceSupported: Set<SEALanguage>,
        packStatuses: [SEALanguage: LanguagePackStatus]
    ) {
        self.mlxReady = mlxReady
        self.mlxModelID = mlxModelID
        self.appleIntelligenceSupported = appleIntelligenceSupported
        self.packStatuses = packStatuses
    }
}

/// Single source of truth for selecting the local backend used by both translation execution and Settings badges.
public enum TranslationRouter {
    public static func route(
        for language: SEALanguage,
        useMLXForAll: Bool,
        useAppleIntelligence: Bool,
        fallbackMalayToIndonesian: Bool,
        capabilities: TranslationCapabilities
    ) -> TranslationRoute {
        if useMLXForAll && capabilities.mlxReady {
            return .mlx(modelID: capabilities.mlxModelID, isGlobalOverride: true)
        }

        if language == .tagalog {
            return capabilities.mlxReady
                ? .mlx(modelID: capabilities.mlxModelID, isGlobalOverride: false)
                : .needsMLXSetup(.tagalog)
        }

        if language == .malay {
            if capabilities.mlxReady {
                return .mlx(modelID: capabilities.mlxModelID, isGlobalOverride: false)
            }
            if fallbackMalayToIndonesian {
                let idStatus = capabilities.packStatuses[.indonesian] ?? .checking
                return .applePack(effectiveLanguage: .indonesian, status: idStatus)
            }
            return .needsMLXSetup(.malay)
        }

        let packStatus = capabilities.packStatuses[language] ?? .checking
        if useAppleIntelligence && capabilities.appleIntelligenceSupported.contains(language) {
            return .appleIntelligence(packStatus: packStatus)
        }

        return .applePack(effectiveLanguage: language, status: packStatus)
    }
}

/// Validates translated text before it is cached or displayed.
public enum TranslationValidator {
    public static func validate(
        original: String,
        translated: String,
        filterSystemMessages: Bool,
        skipEnglishMessages: Bool,
        parser: ChatLineParser = ChatLineParser()
    ) -> String? {
        let trimmed = translated.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if filterSystemMessages && parser.isSystemText(trimmed) {
            return nil
        }

        if ScriptClassifier.containsUntranslatedNonEnglishScript(trimmed) {
            return nil
        }

        if skipEnglishMessages && ScriptClassifier.isPureLatinOrASCII(original) {
            let normSource = LineDeduplicator.normalize(original)
            let normTranslated = LineDeduplicator.normalize(trimmed)
            let compactSource = normSource.filter { !$0.isWhitespace }
            let compactTranslated = normTranslated.filter { !$0.isWhitespace }
            if compactSource == compactTranslated
                || LineDeduplicator.similarity(normSource, normTranslated) >= 0.88 {
                return nil
            }
        }

        return trimmed
    }
}
